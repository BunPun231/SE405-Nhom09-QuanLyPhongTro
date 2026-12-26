package com.roomrental.modules.finance.application.service;

import com.roomrental.common.exception.BaseException;
import com.roomrental.common.util.SecurityUtils;
import com.roomrental.modules.finance.application.dto.*;
import com.roomrental.modules.finance.application.event.PaymentReceivedEvent;
import com.roomrental.modules.finance.domain.model.Invoice;
import com.roomrental.modules.finance.domain.model.Transaction;
import com.roomrental.modules.finance.domain.model.Transaction.PaymentMethod;
import com.roomrental.modules.finance.domain.model.Transaction.TransactionStatus;
import com.roomrental.modules.contract.domain.model.Contract;
import com.roomrental.modules.contract.domain.repository.ContractRepository;
import com.roomrental.modules.finance.domain.model.Invoice;
import com.roomrental.modules.finance.domain.repository.InvoiceRepository;
import com.roomrental.modules.finance.domain.repository.ResidentBalanceRepository;
import com.roomrental.modules.finance.domain.repository.TransactionRepository;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.Comparator;
import java.util.List;
import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import com.roomrental.common.util.TenantContext;

@Service
public class PaymentService {

    private static final org.slf4j.Logger log = org.slf4j.LoggerFactory.getLogger(PaymentService.class);

    private final TransactionRepository transactionRepository;
    private final InvoiceRepository invoiceRepository;
    private final ContractRepository contractRepository;
    private final ResidentBalanceRepository residentBalanceRepository;
    private final ApplicationEventPublisher eventPublisher;
    private final SettlementService settlementService;

    public PaymentService(
            TransactionRepository transactionRepository,
            InvoiceRepository invoiceRepository,
            ContractRepository contractRepository,
            ResidentBalanceRepository residentBalanceRepository,
            ApplicationEventPublisher eventPublisher,
            SettlementService settlementService) {
        this.transactionRepository = transactionRepository;
        this.invoiceRepository = invoiceRepository;
        this.contractRepository = contractRepository;
        this.residentBalanceRepository = residentBalanceRepository;
        this.eventPublisher = eventPublisher;
        this.settlementService = settlementService;
    }

    @Transactional(rollbackFor = Exception.class)
    public TransactionResult processWebhook(PaymentWebhookCommand command) {
        // Handle SePay test webhook signal cleanly
        if ("SEPAYTEST".equalsIgnoreCase(command.memo())) {
            log.info("Received SePay test webhook request. Returning dummy success payload.");
            return new TransactionResult(
                    0L,
                    0L,
                    command.amount(),
                    BigDecimal.ZERO,
                    BigDecimal.ZERO,
                    command.transactionRef() != null ? command.transactionRef() : "SEPAY-TEST-REF",
                    "VIETQR",
                    command.bankCode(),
                    "SUCCESS",
                    OffsetDateTime.now()
            );
        }


        // Idempotency check
        if (transactionRepository.findByTransactionRef(command.transactionRef()).isPresent()) {
            throw BaseException.conflict("Giao dịch đã được xử lý");
        }

        // Parse invoice ID from memo. e.g. "PT88" -> 88
        Long invoiceId = parseInvoiceIdFromMemo(command.memo());
        if (invoiceId == null) {
            throw BaseException.badRequest("Không xác định được hóa đơn từ nội dung chuyển khoản: " + command.memo());
        }


        // 1. Bypass tenant filter to resolve tenant ID natively
        UUID tenantId = invoiceRepository.findTenantIdByInvoiceIdNative(invoiceId)
                .orElseThrow(() -> BaseException.notFound("Invoice", invoiceId));

        String previousTenantId = TenantContext.getCurrentTenantId();
        try {
            // 2. Bound the execution context securely to this tenant
            TenantContext.setCurrentTenantId(tenantId.toString());

            Invoice invoice = invoiceRepository.findById(invoiceId)
                    .orElseThrow(() -> BaseException.notFound("Invoice", invoiceId));

            if (invoice.isDeleted() || invoice.getStatus() == Invoice.InvoiceStatus.VOID) {
                throw BaseException.badRequest("Không thể thanh toán hóa đơn đã xóa hoặc đã hủy");
            }
            if (invoice.getStatus() == Invoice.InvoiceStatus.PAID) {
                throw BaseException.badRequest("Hóa đơn đã được thanh toán");
            }

            Transaction tx = new Transaction();
            tx.setAmount(command.amount());
            tx.setTransactionRef(command.transactionRef());
            tx.setPaymentMethod(PaymentMethod.VIETQR);
            tx.setBankCode(command.bankCode());
            tx.setRawWebhookData(command.rawData());
            tx.setPaidAt(OffsetDateTime.now());
            tx.setCreatedAt(OffsetDateTime.now());
            tx.setTenantId(tenantId);
            tx.setInvoiceId(invoiceId);
            tx.setStatus(TransactionStatus.SUCCESS);

            BigDecimal overpaidAmount = handleInvoicePayment(invoice, command.amount());
            tx.setOverpaidAmount(overpaidAmount);
            tx.setCreditBalanceSnapshot(getCurrentResidentBalance(invoice.getContractId()));

            Transaction saved = transactionRepository.save(tx);

            eventPublisher.publishEvent(new PaymentReceivedEvent(
                saved.getTenantId(), null, "SYSTEM",
                saved.getId(), saved.getInvoiceId(), saved.getAmount().toPlainString()
            ));

            return toResult(saved);

        } finally {
            // 3. Clear/restore TenantContext boundary in finally block
            if (previousTenantId != null) {
                TenantContext.setCurrentTenantId(previousTenantId);
            } else {
                TenantContext.clear();
            }
        }
    }

    @Transactional(rollbackFor = Exception.class)
    public TransactionResult processManualPayment(PaymentManualCommand command) {
        UUID tenantId = SecurityUtils.requireTenantId();
        Invoice invoice = invoiceRepository.findByIdAndTenantId(command.invoiceId(), tenantId)
            .orElseThrow(() -> BaseException.notFound("Invoice", command.invoiceId()));

        if (invoice.isDeleted() || invoice.getStatus() == Invoice.InvoiceStatus.VOID) {
            throw BaseException.badRequest("Không thể thanh toán hóa đơn đã xóa hoặc đã hủy");
        }
        if (invoice.getStatus() == Invoice.InvoiceStatus.PAID) {
            throw BaseException.badRequest("Hóa đơn đã được thanh toán");
        }

        Transaction tx = new Transaction();
        tx.setTenantId(tenantId);
        tx.setInvoiceId(invoice.getId());
        tx.setAmount(command.amount());
        tx.setTransactionRef("MANUAL-" + UUID.randomUUID().toString().substring(0, 8));
        tx.setPaymentMethod(PaymentMethod.valueOf(command.paymentMethod()));
        tx.setStatus(TransactionStatus.SUCCESS);
        tx.setPaidAt(OffsetDateTime.now());
        tx.setCreatedAt(OffsetDateTime.now());

        BigDecimal overpaidAmount = handleInvoicePayment(invoice, command.amount());
        tx.setOverpaidAmount(overpaidAmount);
        tx.setCreditBalanceSnapshot(getCurrentResidentBalance(invoice.getContractId()));

        Transaction saved = transactionRepository.save(tx);

        eventPublisher.publishEvent(new PaymentReceivedEvent(
            tenantId, SecurityUtils.getCurrentUserId(), SecurityUtils.getCurrentRole(),
            saved.getId(), saved.getInvoiceId(), saved.getAmount().toPlainString()
        ));

        return toResult(saved);
    }

    @Transactional(readOnly = true)
    public Page<TransactionResult> getTransactions(Pageable pageable) {
        return getTransactions(null, pageable);
    }

    /**
     * UC79 - Lịch sử giao dịch, mới nhất trước (BR79.3).
     * Quản lý thấy toàn bộ giao dịch của mình; Khách thuê chỉ thấy giao dịch gắn với hóa đơn
     * của hợp đồng mình là người đại diện (BR79.1 / BR111). {@code invoiceId} lọc theo một hóa đơn (BR75.7).
     */
    @Transactional(readOnly = true)
    public Page<TransactionResult> getTransactions(Long invoiceId, Pageable pageable) {
        UUID tenantId = SecurityUtils.requireTenantId();
        boolean isResident = "RESIDENT".equalsIgnoreCase(SecurityUtils.getCurrentRole());

        if (!isResident && invoiceId == null) {
            Pageable sorted = pageable;
            if (pageable != null && pageable.isPaged() && pageable.getSort().isUnsorted()) {
                sorted = PageRequest.of(pageable.getPageNumber(), pageable.getPageSize(),
                        Sort.by(Sort.Order.desc("paidAt"), Sort.Order.desc("id")));
            }
            return transactionRepository.findByTenantId(tenantId, sorted).map(this::toResult);
        }

        List<Long> invoiceIds;
        if (isResident) {
            UUID userId = SecurityUtils.getCurrentUserId();
            List<Long> contractIds = contractRepository.findByTenantId(tenantId).stream()
                    .filter(c -> c.getPrimaryResidentUserId() != null && c.getPrimaryResidentUserId().equals(userId))
                    .map(Contract::getId)
                    .toList();
            if (contractIds.isEmpty()) {
                return Page.empty(pageable == null ? Pageable.unpaged() : pageable);
            }
            invoiceIds = invoiceRepository.findByTenantIdAndContractIdIn(tenantId, contractIds, Pageable.unpaged())
                    .getContent().stream().map(Invoice::getId).toList();
            if (invoiceId != null) {
                invoiceIds = invoiceIds.contains(invoiceId) ? List.of(invoiceId) : List.of();
            }
        } else {
            invoiceRepository.findByIdAndTenantId(invoiceId, tenantId)
                    .orElseThrow(() -> BaseException.notFound("Invoice", invoiceId));
            invoiceIds = List.of(invoiceId);
        }

        List<TransactionResult> all = invoiceIds.stream()
                .flatMap(id -> transactionRepository.findByInvoiceId(id).stream())
                .filter(tx -> tenantId.equals(tx.getTenantId()))
                .sorted(Comparator.comparing(Transaction::getPaidAt, Comparator.nullsLast(Comparator.reverseOrder()))
                        .thenComparing(Transaction::getId, Comparator.nullsLast(Comparator.reverseOrder())))
                .map(this::toResult)
                .toList();
        if (pageable == null || pageable.isUnpaged()) {
            return new PageImpl<>(all);
        }
        int from = (int) Math.min(pageable.getOffset(), all.size());
        int to = Math.min(from + pageable.getPageSize(), all.size());
        return new PageImpl<>(all.subList(from, to), pageable, all.size());
    }

    @Transactional(rollbackFor = Exception.class)
    public TransactionResult reconcileTransaction(PaymentReconcileCommand command) {
        UUID tenantId = SecurityUtils.requireTenantId();
        Transaction tx = transactionRepository.findById(command.transactionId())
            .orElseThrow(() -> BaseException.notFound("Transaction", command.transactionId()));

        if (tx.getStatus() != TransactionStatus.PENDING_RECONCILE) {
            throw BaseException.badRequest("Giao dịch không ở trạng thái chờ đối soát");
        }

        Invoice invoice = invoiceRepository.findByIdAndTenantId(command.invoiceId(), tenantId)
            .orElseThrow(() -> BaseException.notFound("Invoice", command.invoiceId()));

        if (invoice.isDeleted() || invoice.getStatus() == Invoice.InvoiceStatus.VOID) {
            throw BaseException.badRequest("Không thể thanh toán hóa đơn đã xóa hoặc đã hủy");
        }
        if (invoice.getStatus() == Invoice.InvoiceStatus.PAID) {
            throw BaseException.badRequest("Hóa đơn đã được thanh toán");
        }

        tx.setTenantId(tenantId);
        tx.setInvoiceId(invoice.getId());
        tx.setStatus(TransactionStatus.SUCCESS);

        BigDecimal overpaidAmount = handleInvoicePayment(invoice, tx.getAmount());
        tx.setOverpaidAmount(overpaidAmount);
        tx.setCreditBalanceSnapshot(getCurrentResidentBalance(invoice.getContractId()));
        Transaction saved = transactionRepository.save(tx);

        eventPublisher.publishEvent(new PaymentReceivedEvent(
            tenantId, SecurityUtils.getCurrentUserId(), SecurityUtils.getCurrentRole(),
            saved.getId(), saved.getInvoiceId(), saved.getAmount().toPlainString()
        ));

        return toResult(saved);
    }

    private Long parseInvoiceIdFromMemo(String memo) {
        if (memo == null) return null;
        String upper = memo.toUpperCase().trim();
        // Match INV-88, PT88, INV88, PT-88, etc.
        Pattern pattern = Pattern.compile("(?:INV|PT)-?(\\d+)");
        Matcher matcher = pattern.matcher(upper);
        if (matcher.find()) {
            return Long.parseLong(matcher.group(1));
        }
        // Fallback: search for any sequence of digits if there's no prefix
        Pattern fallbackPattern = Pattern.compile("(\\d+)");
        Matcher fallbackMatcher = fallbackPattern.matcher(upper);
        if (fallbackMatcher.find()) {
            return Long.parseLong(fallbackMatcher.group(1));
        }
        return null;
    }

    private TransactionResult toResult(Transaction tx) {
        return new TransactionResult(
            tx.getId(),
            tx.getInvoiceId(),
            tx.getAmount(),
            tx.getOverpaidAmount(),
            tx.getCreditBalanceSnapshot() != null ? tx.getCreditBalanceSnapshot() : BigDecimal.ZERO,
            tx.getTransactionRef(),
            tx.getPaymentMethod() != null ? tx.getPaymentMethod().name() : null,
            tx.getBankCode(),
            tx.getStatus() != null ? tx.getStatus().name() : null,
            tx.getPaidAt()
        );
    }

    private BigDecimal getCurrentResidentBalance(Long contractId) {
        return contractRepository.findById(contractId)
            .map(c -> residentBalanceRepository.findById(c.getPrimaryResidentUserId())
                .map(rb -> rb.getBalance())
                .orElse(BigDecimal.ZERO))
            .orElse(BigDecimal.ZERO);
    }

    private BigDecimal handleInvoicePayment(Invoice invoice, BigDecimal amount) {
        BigDecimal overpaid = invoice.applyPayment(amount);
        invoiceRepository.save(invoice);

        // Auto-finalize contract when a SETTLEMENT invoice becomes fully paid
        if (invoice.getInvoiceType() == Invoice.InvoiceType.SETTLEMENT
                && invoice.getStatus() == Invoice.InvoiceStatus.PAID) {
            settlementService.autoFinalizeSettlementPayment(invoice.getContractId(), invoice.getId());
        }

        if (overpaid.compareTo(BigDecimal.ZERO) > 0) {
            contractRepository.findByIdAndTenantId(invoice.getContractId(), invoice.getTenantId())
                .ifPresent(contract -> {
                    UUID residentId = contract.getPrimaryResidentUserId();
                    com.roomrental.modules.finance.domain.model.ResidentBalance residentBalance = residentBalanceRepository.findById(residentId)
                        .orElseGet(() -> {
                            com.roomrental.modules.finance.domain.model.ResidentBalance rb = new com.roomrental.modules.finance.domain.model.ResidentBalance();
                            rb.setResidentUserId(residentId);
                            return rb;
                        });
                    residentBalance.addBalance(overpaid);
                    residentBalanceRepository.save(residentBalance);
                });
        }
        return overpaid;
    }
}

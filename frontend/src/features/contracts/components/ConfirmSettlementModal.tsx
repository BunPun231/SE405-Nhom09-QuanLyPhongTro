import { useEffect, useState } from "react";
import { Modal } from "@/components/ui/Modal";
import { Button } from "@/components/ui/Button";
import { contractService, type ContractResult, type SettlementCalculateResult } from "@/services/contractService";
import { formatCurrency } from "@/lib/utils";
import { extractError } from "@/lib/api";

interface ConfirmSettlementModalProps {
  isOpen: boolean;
  onClose: () => void;
  contract: ContractResult;
  onSuccess: () => void;
}

export function ConfirmSettlementModal({ isOpen, onClose, contract, onSuccess }: ConfirmSettlementModalProps) {
  const [calcResult, setCalcResult] = useState<SettlementCalculateResult | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");

  const moveOutDate = contract.intendedMoveOutDate || new Date().toISOString().slice(0, 10);

  useEffect(() => {
    if (!isOpen) return;
    setCalcResult(null);
    setError("");
    contractService
      .calculateSettlement({ contractId: contract.id, moveOutDate })
      .then(setCalcResult)
      .catch((err) => setError(extractError(err)));
  }, [isOpen, contract.id, moveOutDate]);

  const handleConfirm = async () => {
    setError("");
    setLoading(true);
    try {
      await contractService.confirmSettlement(contract.id, { moveOutDate });
      onSuccess();
    } catch (err) {
      setError(extractError(err));
    } finally {
      setLoading(false);
    }
  };

  return (
    <Modal isOpen={isOpen} onClose={onClose} title={`Hoàn tất tất toán hợp đồng #${contract.id}`} size="lg">
      <div className="space-y-4 max-h-[75vh] overflow-y-auto px-1">
        {error && (
          <div className="rounded-xl bg-red-50 border border-red-100 p-3 text-sm text-red-700">{error}</div>
        )}

        <div className="bg-amber-50 border border-amber-200 rounded-xl p-3 text-sm text-amber-800">
          Hợp đồng đang chờ tất toán. Vui lòng đảm bảo hóa đơn tất toán đã được thanh toán đầy đủ trước khi xác nhận hoàn tất.
        </div>

        <div className="bg-brand-deep/5 p-4 rounded-xl border border-brand-deep/10 space-y-2">
          <h3 className="font-bold text-brand-ink mb-2">Tổng kết công nợ đã tính</h3>

          <div className="flex justify-between text-sm">
            <span className="text-slate-500">Tiền cọc ban đầu:</span>
            <span className="font-medium">{formatCurrency(calcResult?.deposit || 0)}</span>
          </div>
          <div className="flex justify-between text-sm">
            <span className="text-slate-500">Nợ hóa đơn chưa đóng:</span>
            <span className="font-medium text-rose-600">{formatCurrency(calcResult?.currentDebt || 0)}</span>
          </div>
          <div className="flex justify-between text-sm">
            <span className="text-slate-500">Tiền phòng theo ngày:</span>
            <span className="font-medium">{formatCurrency(calcResult?.proRatedRent || 0)}</span>
          </div>
          <div className="flex justify-between text-sm">
            <span className="text-slate-500">Tiền điện nước cuối kỳ:</span>
            <span className="font-medium">{formatCurrency(calcResult?.finalUtilities || 0)}</span>
          </div>
          <div className="flex justify-between text-sm">
            <span className="text-slate-500">Chi phí khấu trừ tài sản:</span>
            <span className="font-medium text-rose-600">{formatCurrency(calcResult?.repairFees || 0)}</span>
          </div>

          <div className="pt-2 mt-2 border-t border-brand-deep/10 flex justify-between font-bold">
            <span>Tổng thanh toán ({calcResult?.netAmount! >= 0 ? "Khách nhận lại" : "Khách đóng thêm"}):</span>
            <span className={calcResult?.netAmount! >= 0 ? "text-emerald-600" : "text-rose-600"}>
              {formatCurrency(Math.abs(calcResult?.netAmount || 0))}
            </span>
          </div>
        </div>

        <div className="pt-4 border-t border-slate-100 flex justify-end gap-2">
          <Button type="button" variant="outline" onClick={onClose} disabled={loading}>Hủy</Button>
          <Button onClick={handleConfirm} disabled={loading} className="bg-emerald-600 hover:bg-emerald-700 text-white">
            {loading ? "Đang xử lý..." : "Xác nhận hoàn tất tất toán"}
          </Button>
        </div>
      </div>
    </Modal>
  );
}

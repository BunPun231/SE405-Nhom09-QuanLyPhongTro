package com.roomrental.modules.notification;

import com.roomrental.common.exception.BaseException;
import com.roomrental.modules.notification.application.service.NotificationQueryService;
import com.roomrental.modules.notification.application.service.NotificationService;
import com.roomrental.modules.notification.application.service.PushNotificationService;
import com.roomrental.modules.notification.domain.model.Notification;
import com.roomrental.modules.notification.domain.model.NotificationOutbox;
import com.roomrental.modules.notification.domain.model.NotificationType;
import com.roomrental.modules.notification.domain.repository.NotificationOutboxRepository;
import com.roomrental.modules.notification.domain.repository.NotificationRepository;
import com.roomrental.modules.notification.interfaces.rest.dto.NotificationResult;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.messaging.MessagingException;
import org.springframework.messaging.simp.SimpMessagingTemplate;

import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@DisplayName("Thông báo")
class NotificationServicesTest {

    private final NotificationRepository repository = mock(NotificationRepository.class);
    private final NotificationOutboxRepository outbox = mock(NotificationOutboxRepository.class);
    private final SimpMessagingTemplate messaging = mock(SimpMessagingTemplate.class);
    private final NotificationService service = new NotificationService(repository, outbox, messaging);
    private final NotificationQueryService queries = new NotificationQueryService(repository);
    private final UUID tenantId = UUID.randomUUID();
    private final UUID userId = UUID.randomUUID();

    private Notification notification(NotificationType type) {
        return new Notification(tenantId, userId, "Tiêu đề", "Nội dung", type, "/invoices/1");
    }

    @ParameterizedTest
    @EnumSource(NotificationType.class)
    @DisplayName("tạo thông báo: lưu, xếp hàng đẩy và gửi realtime")
    void create(NotificationType type) {
        when(repository.save(any(Notification.class))).thenAnswer(c -> c.getArgument(0));

        Notification saved = service.createNotification(tenantId, userId, "Tiêu đề", "Nội dung", type, "/a");

        assertThat(saved.getRecipientUserId()).isEqualTo(userId);
        assertThat(saved.isRead()).isFalse();
        verify(outbox).save(any(NotificationOutbox.class));
        verify(messaging).convertAndSend(eq("/queue/notifications-" + userId), any(NotificationResult.class));
    }

    @Test
    @DisplayName("WebSocket lỗi không làm hỏng việc tạo thông báo")
    void websocketFailureIsSwallowed() {
        when(repository.save(any(Notification.class))).thenAnswer(c -> c.getArgument(0));
        doThrow(new MessagingException("down")).when(messaging).convertAndSend(any(String.class), any(Object.class));

        assertThatCode(() -> service.createNotification(
                tenantId, userId, "a", "b", NotificationType.values()[0], null))
                .doesNotThrowAnyException();
        verify(outbox).save(any(NotificationOutbox.class));
    }

    @Test
    @DisplayName("danh sách và số chưa đọc")
    void listAndCount() {
        PageRequest pageable = PageRequest.of(0, 10);
        NotificationType type = NotificationType.values()[0];
        when(repository.findByRecipientUserId(userId, pageable))
                .thenReturn(new PageImpl<>(List.of(notification(type))));
        when(repository.countUnreadByRecipientUserId(userId)).thenReturn(4L);

        assertThat(queries.getNotificationsForUser(userId, pageable).getContent())
                .singleElement()
                .satisfies(n -> {
                    assertThat(n.type()).isEqualTo(type.name());
                    assertThat(n.actionUrl()).isEqualTo("/invoices/1");
                });
        assertThat(queries.countUnread(userId)).isEqualTo(4);
    }

    @Test
    @DisplayName("đánh dấu đã đọc")
    void markRead() {
        Notification notification = notification(NotificationType.values()[0]);
        when(repository.findByIdAndRecipientUserId(1L, userId)).thenReturn(Optional.of(notification));
        when(repository.save(notification)).thenReturn(notification);

        assertThat(queries.markAsRead(1L, userId).isRead()).isTrue();

        queries.markAllAsRead(userId);
        verify(repository).markAllAsRead(userId);
    }

    @Test
    @DisplayName("không đọc được thông báo của người khác")
    void markForeign() {
        when(repository.findByIdAndRecipientUserId(1L, userId)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> queries.markAsRead(1L, userId))
                .isInstanceOf(BaseException.class)
                .hasMessageContaining("thông báo");
    }

    @Test
    @DisplayName("chuyển đổi từ null và loại rỗng")
    void mappingEdges() {
        assertThat(NotificationResult.fromDomain(null)).isNull();
        assertThat(NotificationResult.fromDomain(new Notification()).type()).isNull();
    }

    @Test
    @DisplayName("chưa khởi tạo Firebase thì bỏ qua việc đẩy")
    void pushSkippedWithoutFirebase() {
        assertThatCode(() -> new PushNotificationService().sendPushNotification("token", "a", "b", Map.of()))
                .doesNotThrowAnyException();
    }
}

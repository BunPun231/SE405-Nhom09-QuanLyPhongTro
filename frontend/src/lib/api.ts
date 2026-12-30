import axios, { type AxiosError, type InternalAxiosRequestConfig } from "axios";
import { useTenantStore } from "@/store/tenantStore";
import { useAuthStore } from "@/store/authStore";

const BASE_URL = import.meta.env.VITE_API_BASE_URL ?? "http://localhost:8080";
const TENANT_HEADER = import.meta.env.VITE_TENANT_HEADER ?? "X-Tenant-Id";

export const api = axios.create({
  baseURL: BASE_URL,
  timeout: 30000,
});

// Request interceptor — attach JWT + Tenant-Id
api.interceptors.request.use((config: InternalAxiosRequestConfig) => {
  const tenantId = useTenantStore.getState().tenantId;
  const token = useAuthStore.getState().accessToken;

  if (tenantId) {
    config.headers[TENANT_HEADER] = tenantId;
  }
  if (token) {
    config.headers["Authorization"] = `Bearer ${token}`;
  }

  return config;
});

// Response interceptor — handle 401 → logout
api.interceptors.response.use(
  (response) => response,
  async (error: AxiosError) => {
    if (error.response?.status === 401) {
      // Token expired or invalid — clear session and redirect to login
      useAuthStore.getState().logout();
    }
    return Promise.reject(error);
  }
);

/** Câu tiếng Việt theo mã HTTP, dùng khi backend không gửi kèm câu thông báo. */
function messageForStatus(status: number): string {
  if (status === 400) return "Dữ liệu gửi lên chưa hợp lệ. Vui lòng kiểm tra lại.";
  if (status === 401) return "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.";
  if (status === 403) return "Bạn không có quyền thực hiện thao tác này.";
  if (status === 404) return "Không tìm thấy dữ liệu yêu cầu.";
  if (status === 409) return "Dữ liệu bị trùng hoặc đã thay đổi. Vui lòng tải lại và thử lại.";
  if (status === 413) return "Tệp gửi lên quá lớn.";
  if (status >= 500) return "Hệ thống đang gặp sự cố. Vui lòng thử lại sau.";
  return "Đã xảy ra lỗi. Vui lòng thử lại.";
}

/** Helper: extract error message from backend response (luôn trả câu tiếng Việt) */
export function extractError(error: unknown): string {
  if (axios.isAxiosError(error)) {
    const data = error.response?.data as { message?: string } | undefined;
    if (data?.message?.trim()) return data.message;
    if (error.code === "ECONNABORTED" || error.code === "ETIMEDOUT") {
      return "Máy chủ phản hồi quá lâu. Vui lòng thử lại sau.";
    }
    if (!error.response) return "Không kết nối được máy chủ. Vui lòng kiểm tra mạng và thử lại.";
    // Lỗi mặc định của Spring/proxy chỉ có trường `error` tiếng Anh ("Not Found"...): không hiện ra.
    return messageForStatus(error.response.status);
  }
  if (error instanceof Error) {
    // Hide raw JS technical errors from the user UI
    if (error.name === 'TypeError' || error.name === 'ReferenceError') {
      console.error("Technical Error:", error);
      return "Đã xảy ra lỗi hệ thống cục bộ. Vui lòng thử lại hoặc tải lại trang.";
    }
    return error.message;
  }
  return "Đã xảy ra lỗi không xác định";
}

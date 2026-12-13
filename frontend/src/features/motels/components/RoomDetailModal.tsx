import { useState } from "react";
import { Modal } from "@/components/ui/Modal";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { RoomResult, roomService } from "@/services/motelService";
import { contractService, type ContractResult } from "@/services/contractService";
import { ContractDetailModal } from "@/features/contracts/pages/ContractListPage";
import { formatCurrency, formatVnStyle, stripVnStyle } from "@/lib/utils";
import { extractError } from "@/lib/api";
import { useToast } from "@/components/ui/Toast";
import { useConfirm } from "@/components/ui/ConfirmDialog";

interface RoomDetailModalProps {
  isOpen: boolean;
  onClose: () => void;
  room: RoomResult;
  onSuccess?: () => void;
}

export function RoomDetailModal({ isOpen, onClose, room, onSuccess }: RoomDetailModalProps) {
  const toast = useToast();
  const confirm = useConfirm();
  const [isEditing, setIsEditing] = useState(false);
  const [status, setStatus] = useState(room.status);

  // contract detail modal
  const [showContract, setShowContract] = useState(false);
  const [contract, setContract] = useState<ContractResult | null>(null);
  const [contractLoading, setContractLoading] = useState(false);
  
  // form state
  const [roomNumber, setRoomNumber] = useState(room.roomNumber);
  const [floor, setFloor] = useState(room.floor.toString());
  const [area, setArea] = useState(room.area?.toString() || "");
  const [basePrice, setBasePrice] = useState(room.basePrice.toString());
  const [description, setDescription] = useState(room.description || "");

  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");

  const handleUpdateStatus = async (newStatus: string) => {
    try {
      await roomService.updateStatus(room.motelId, room.hashid, { status: newStatus });
      setStatus(newStatus as any);
      onSuccess?.();
    } catch (err) {
      toast.error(extractError(err));
      setStatus(room.status);
    }
  };

  const handleSaveInfo = async (e: React.FormEvent) => {
    e.preventDefault();
    setLoading(true);
    setError("");
    try {
      await roomService.update(room.motelId, room.hashid, {
        roomNumber: roomNumber.trim(),
        floor: parseInt(floor, 10),
        area: area ? parseFloat(area) : undefined,
        basePrice: parseFloat(basePrice),
        description: description.trim() || undefined,
      });
      setIsEditing(false);
      onSuccess?.();
    } catch (err) {
      setError(extractError(err));
    } finally {
      setLoading(false);
    }
  };

  const handleDelete = async () => {
    const ok = await confirm({
      title: "Xóa phòng",
      message: `Xóa phòng ${room.roomNumber}? Thao tác này không thể hoàn tác.`,
      confirmText: "Xóa phòng",
      variant: "danger",
    });
    if (!ok) return;
    try {
      await roomService.delete(room.motelId, room.hashid);
      toast.success("Đã xóa phòng thành công");
      onClose();
      onSuccess?.();
    } catch (err) {
      toast.error(extractError(err));
    }
  };

  const handleViewContract = async () => {
    setShowContract(true);
    if (contract) return;
    setContractLoading(true);
    try {
      const active = await contractService.listActive();
      const found = active.find((c) => c.roomId === room.id) ?? null;
      setContract(found);
      if (!found) {
        toast.warning("Không tìm thấy hợp đồng đang hiệu lực cho phòng này");
      }
    } catch (err) {
      toast.error(extractError(err));
    } finally {
      setContractLoading(false);
    }
  };

  return (
    <Modal isOpen={isOpen} onClose={onClose} title={`Chi tiết phòng - ${room.roomNumber}`} size="lg">
      <div className="space-y-6">
        <div className="flex items-center justify-between">
          <div className="flex gap-2 items-center">
            <span className="text-sm text-slate-500">Trạng thái:</span>
            <select 
              className="text-sm font-medium rounded-lg border border-slate-200 px-3 py-1.5 focus:outline-none focus:ring-1 focus:ring-brand-deep"
              value={status}
              onChange={(e) => handleUpdateStatus(e.target.value)}
              disabled={room.status === 'RENTED'}
            >
              <option value="AVAILABLE">Trống</option>
              <option value="RENTED" disabled>Đang thuê</option>
              <option value="DEPOSITED">Đặt cọc</option>
              <option value="REPAIRING">Sửa chữa</option>
              <option value="OUT_OF_BUSINESS">Ngừng hoạt động</option>
            </select>
          </div>
          <Button variant="outline" size="sm" onClick={() => setIsEditing(!isEditing)}>
            {isEditing ? "Hủy sửa" : "Chỉnh sửa thông tin"}
          </Button>
        </div>

        {error && (
          <div className="rounded-xl bg-red-50 border border-red-100 p-3 text-sm text-red-700">
            {error}
          </div>
        )}

        {isEditing ? (
          <form className="space-y-4" onSubmit={handleSaveInfo}>
            <div className="grid grid-cols-2 gap-4">
              <Input label="Tên/Số phòng" value={roomNumber} onChange={(e) => setRoomNumber(e.target.value)} required />
              <Input label="Tầng" type="number" value={floor} onChange={(e) => setFloor(e.target.value)} required />
              <Input label="Diện tích (m²)" type="number" step="0.1" value={area} onChange={(e) => setArea(e.target.value)} />
              <Input
                label="Giá thuê/tháng"
                type="text"
                value={formatVnStyle(basePrice)}
                onChange={(e) => setBasePrice(stripVnStyle(e.target.value))}
                required
              />
              <Input label="Ghi chú" value={description} onChange={(e) => setDescription(e.target.value)} />
            </div>
            <div className="flex justify-end pt-4">
              <Button type="submit" disabled={loading}>
                {loading ? "Đang lưu..." : "Lưu thay đổi"}
              </Button>
            </div>
          </form>
        ) : (
          <div className="grid grid-cols-2 gap-y-4 text-sm">
            <div>
              <p className="text-slate-500 mb-1">Tầng</p>
              <p className="font-medium text-slate-900">{room.floor}</p>
            </div>
            <div>
              <p className="text-slate-500 mb-1">Diện tích</p>
              <p className="font-medium text-slate-900">{room.area ? `${room.area} m²` : "—"}</p>
            </div>
            <div>
              <p className="text-slate-500 mb-1">Giá thuê</p>
              <p className="font-medium text-brand-deep">{formatCurrency(room.basePrice)}/tháng</p>
            </div>
            <div>
              <p className="text-slate-500 mb-1">Số người đang ở</p>
              <p className="font-medium text-slate-900">{room.currentResidentsCount} người</p>
            </div>
            {room.description && (
              <div className="col-span-2">
                <p className="text-slate-500 mb-1">Ghi chú</p>
                <p className="font-medium text-slate-900">{room.description}</p>
              </div>
            )}
          </div>
        )}

        <div className="pt-6 border-t border-slate-100">
          <h3 className="font-semibold text-brand-ink mb-4">Khách đang thuê</h3>
          {room.status === "RENTED" && room.currentResidentsCount > 0 ? (
            <div className="bg-slate-50 p-4 rounded-lg flex justify-between items-center border border-slate-200">
              <div>
                <p className="font-medium text-brand-ink">Có khách đang ở</p>
                <p className="text-sm text-slate-500">({room.currentResidentsCount} người)</p>
              </div>
              {/* Open active contract of this room in a modal */}
              <Button variant="outline" size="sm" onClick={handleViewContract}>Xem hợp đồng</Button>
            </div>
          ) : (
            <p className="text-sm text-slate-500 italic">Phòng đang trống</p>
          )}
        </div>
        
        <div className="pt-4 border-t border-slate-100 flex justify-between">
          <Button variant="danger" size="sm" onClick={handleDelete}>Xóa phòng</Button>
          <Button variant="outline" onClick={onClose}>Đóng</Button>
        </div>
      </div>

      {showContract && contractLoading && (
        <Modal isOpen onClose={() => setShowContract(false)} title="Đang tải hợp đồng..." size="sm">
          <div className="py-8 flex justify-center">
            <div className="animate-spin rounded-full h-8 w-8 border-2 border-brand-deep border-t-transparent" />
          </div>
        </Modal>
      )}
      {showContract && contract && (
        <ContractDetailModal
          contract={contract}
          onClose={() => setShowContract(false)}
          onRefresh={() => {}}
          residents={[]}
          rooms={[room]}
        />
      )}
      {showContract && !contract && !contractLoading && (
        <Modal isOpen onClose={() => setShowContract(false)} title={`Hợp đồng - ${room.roomNumber}`} size="sm">
          <div className="py-6 text-center text-sm text-slate-500">
            Phòng này hiện không có hợp đồng đang hiệu lực.
          </div>
          <div className="pt-2 flex justify-end">
            <Button variant="outline" onClick={() => setShowContract(false)}>Đóng</Button>
          </div>
        </Modal>
      )}
    </Modal>
  );
}

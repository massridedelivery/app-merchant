/// Why an order ended without being delivered, in the merchant's words.
///
/// [by] is the backend's `cancelled_by`, [reason] its `cancel_reason` (`reason`
/// in a frame). Either can be missing and new codes can appear: an unknown one
/// falls back to the text for whoever ended the order. Returns null when there
/// is nothing to say beyond the order's status.
String? orderEndingText({String? by, String? reason}) {
  switch (reason) {
    // These say it all, with or without `cancelled_by`.
    case 'restaurant_timeout':
      return 'หมดเวลาตอบรับออเดอร์';
    case 'no_driver':
      return 'ไม่มีไรเดอร์รับออเดอร์นี้';
    case 'customer_no_show':
      return 'ไรเดอร์ติดต่อลูกค้าไม่ได้';
    case 'admin_cancelled':
      return 'ผู้ดูแลระบบยกเลิกออเดอร์นี้';
  }
  switch (by) {
    case 'customer':
      return switch (reason) {
        'changed_mind' => 'ลูกค้ายกเลิก: เปลี่ยนใจ',
        'ordered_by_mistake' => 'ลูกค้ายกเลิก: สั่งผิด',
        'wrong_address' => 'ลูกค้ายกเลิก: ที่อยู่ไม่ถูกต้อง',
        'wait_too_long' => 'ลูกค้ายกเลิก: รอนานเกินไป',
        _ => 'ลูกค้ายกเลิกออเดอร์นี้',
      };
    case 'restaurant':
      return reason == RejectReason.outOfStock.code
          ? 'ร้านยกเลิก: อาหารหมด'
          : 'ร้านปฏิเสธออเดอร์นี้';
    case 'driver':
      return 'ไรเดอร์ส่งออเดอร์นี้ไม่สำเร็จ';
    case 'admin':
      return 'ผู้ดูแลระบบยกเลิกออเดอร์นี้';
    case 'system':
      return 'ระบบยกเลิกออเดอร์นี้';
  }
  return null;
}

/// The reasons `POST /restaurant/orders/{id}/reject` accepts.
enum RejectReason {
  tooBusy('too_busy', 'ออเดอร์เยอะ ทำไม่ทัน'),
  closingSoon('closing_soon', 'ร้านใกล้ปิด'),
  outOfStock('out_of_stock', 'อาหารหมด'),
  other('other', 'อื่นๆ');

  const RejectReason(this.code, this.label);

  final String code;
  final String label;

  /// Characters of the note the backend keeps, counted as Unicode code points.
  static const int noteMaxLength = 500;
}

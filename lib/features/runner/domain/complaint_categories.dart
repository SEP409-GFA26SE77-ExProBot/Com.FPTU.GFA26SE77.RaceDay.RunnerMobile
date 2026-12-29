const complaintCategories = {
  'result-time': 'Sai thời gian thi đấu',
  'ranking': 'Sai thứ hạng / giới tính',
  'missing-checkpoint': 'Thiếu checkpoint / bị ghi DNF sai',
  'disqualification': 'Phản đối quyết định DQ',
  'certificate': 'Sai giấy chứng nhận',
  'registration-info': 'Sai thông tin đăng ký / BIB',
  'checkin-kit': 'Check-in / nhận race kit',
  'organization': 'Tổ chức và vận hành giải',
  'other': 'Khác',
};

String complaintCategoryLabel(String? category) => category == 'photo'
    ? 'Ảnh sự kiện'
    : complaintCategories[category] ?? 'Khác';

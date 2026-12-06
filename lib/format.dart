String two(int n) => n.toString().padLeft(2, '0');

String fmtDate(DateTime d) =>
    '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';

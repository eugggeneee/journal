/// Номер аудитории получает префикс, названное помещение остаётся как в таблице.
String lessonRoomLabel(String room) {
  final label = room.trim();
  return RegExp(r'^\d').hasMatch(label) ? 'ауд. $label' : label;
}

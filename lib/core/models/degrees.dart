/// Codes in [degreelist] not offered at Goa or Hyderabad (A9 Biotechnology,
/// AB Manufacturing). Kept for anyone already on them, never offered anew.
const notOfferedHere = {'A9', 'AB'};

/// [degreelist] without [notOfferedHere], for pickers.
List<String> get offeredDegrees =>
    degreelist.where((d) => !notOfferedHere.contains(d)).toList();

/// Every discipline half a student may pick.
final List<String> degreelist = [
  "B1",
  "B2",
  "B3",
  "B4",
  "B5",
  "B7",
  "A1",
  "A2",
  "A3",
  "A4",
  "A5",
  "A7",
  "A8",
  "A9",
  "AA",
  "AB",
  "AC",
  "AD",
  "AJ",
];

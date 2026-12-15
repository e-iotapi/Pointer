import icons_svg

SRC = """
  static const IconData add = IconData(0xe047, fontFamily: 'MaterialIcons');
  static const IconData chevron_right = IconData(
    0xe15f,
    fontFamily: 'MaterialIcons',
    matchTextDirection: true,
  );
"""
n = icons_svg.icon_names(SRC)
assert n == {0xe047: 'add', 0xe15f: 'chevron_right'}, n
print('ok')

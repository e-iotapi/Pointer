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

# rule 1: the name lib uses wins; two lib names for one code: first alphabetically, the other goes to `also`
SRC2 = SRC + """
  static const IconData keyboard_control = IconData(0xe300, fontFamily: 'MaterialIcons');
  static const IconData more_horiz = IconData(0xe300, fontFamily: 'MaterialIcons');
  static const IconData more_vert = IconData(0xe301, fontFamily: 'MaterialIcons');
  static const IconData more_vert_alias = IconData(0xe301, fontFamily: 'MaterialIcons');
"""
p = icons_svg.pick_names(SRC2, {'more_horiz', 'more_vert_alias', 'more_vert'})
assert p[0xe300] == ('more_horiz', []), p
assert p[0xe301] == ('more_vert', ['more_vert_alias']), p
assert p[0xe047] == ('add', []), p
# rule 2: a lib-only icon (not in any tree) is still wanted
assert icons_svg.wanted_cps([0xe047], {'more_horiz', 'nope'}, icons_svg.icon_aliases(SRC2)) == [0xe047, 0xe300]
print('ok')

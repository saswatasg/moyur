# Moyur's mark

A mor pankh: the peacock feather Krishna wears in his crown, its eye near the tip. Moyur (ময়ূর) is Bengali for peacock, and the feather's eye is the peacock's own signature. In the app, that eye is also the small ring and dot beside whatever is chosen (`ChosenEye`).

The mark was chosen on 4 December 2026 from three concepts made with [logo-design-skill](https://github.com/kaankiziltug/logo-design-skill) (`concepts.png`): A, the peacock's head and crest; B, Moyur's m wearing the crest; and C, the feather. It replaced the earlier P drawn as a pen, which belonged to the name Pavo.

`make_mark.py` builds every file here from the mark's geometry. It also prints the paths that `Icon/icon.swift` (the app icon) and `Design.swift` (`Logomark`, in the welcome and About) draw. To change the mark, edit it in `make_mark.py`, run it, and paste the printed paths into both Swift files.

```bash
python3 Icon/brand/make_mark.py
```

## Files

| File | Use |
|---|---|
| `moyur-mark.svg` | The master: the feather in teal, its eye in gold |
| `moyur-mark-small.svg` | The cut for 16 to 24 px: one split, a wider ring, a larger eye and a thicker quill |
| `moyur-mark-ink.svg`, `-black.svg`, `-white.svg` | One colour: ink, black, and white for dark grounds |
| `moyur-mark-on-dark.svg` | Light teal and gold on Moyur's night colour |
| `moyur-lockup.svg` (and `-ink`, `-white`) | The mark with the word, drawn to match it (not set in a font) |
| `web/` | Favicon (it follows light and dark), touch, web-app and maskable icons, and a `<head>` snippet |
| `concepts.png` | The three concepts it was chosen from |
| `test-sheet.png` | The mark at every size, pixel by pixel, on other grounds, in one colour, mirrored and turned |

## Construction

On a 256 grid, drawn upright and then turned 40° clockwise:
- **The vane** is an egg 108 wide, round at the top and coming to a soft point at the quill. Two splits are cut into each side of its lower half, as a real feather parts there.
- **The eye** is a ring cut out of the vane, with a pupil inside it.
- **The quill** is 8 wide, with a round end.

Every shape runs clockwise and every hole runs the other way, so the files fill with the nonzero rule.

The word is a geometric lowercase:
- strokes 24 wide, x-height 120;
- the m's arches and the o are true circles;
- the y is the u with its stem run on below the line, turning once and ending level.

## Colour

These are the colours of Mor pankh, Moyur's default theme.

| | Hex | Where |
|---|---|---|
| Feather teal | `#0b7a6e` | The mark, the icon's plate, the theme's light accent |
| Light teal | `#3cc2a8` | The mark on dark grounds, the theme's dark accent |
| Gold | `#b8862c` | The eye on light grounds, the theme's light highlight |
| Light gold | `#d4a84b` | The eye on dark grounds and on the icon, the theme's dark highlight |
| Ink | `#0e2a27` | The word, and the mark in one colour on light grounds |
| Paper | `#fafcfa` | The feather on the teal plate |

## Use

- **Clear space:** keep the eye's width (72 units of 256) clear on every side.
- **Smallest size:** the mark at 16 px uses the small cut. The lockup needs at least 96 px of width.
- **Grounds:**
  - teal and gold on white or paper;
  - paper and gold on teal;
  - light teal and gold on dark grounds;
  - one colour wherever two can't print.
- **Don't:**
  - stand it upright or turn it another way;
  - outline it;
  - add gradients, glows or shadows;
  - colour the eye anything but gold or the mark's one colour;
  - set "moyur" in a typeface instead of the drawn word.

The app icon puts the feather in paper and its eye in gold on a teal plate. In the Dark style it is light teal and gold on the night colour, and in the Tinted style all white. A development build uses a yellow plate with an ink mark, so the two are told apart in the Dock.

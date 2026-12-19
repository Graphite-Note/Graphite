---
tags:
  - guide/markdown
---
# Tables

Tables are edited in place: tap a cell and type, as in a spreadsheet.

**Copy this**

```markdown
| Dish | Minutes | Serves |
| --- | ---: | :---: |
| [[Tomato soup]] | 40 | 4 |
| [[Pancakes]] | 25 | 2 |
| [[Lemon cake]] | 60 | 8 |
```

**What you see**

| Dish | Minutes | Serves |
| --- | ---: | :---: |
| [[Tomato soup]] | 40 | 4 |
| [[Pancakes]] | 25 | 2 |
| [[Lemon cake]] | 60 | 8 |

The second line sets each column's alignment: `---:` to the right, `:---:` in the middle.

## Make and change one

1. Choose **Insert** › **Table** (on iPad in the note's **More** menu, on the Mac in the note's toolbar), or on iPhone tap **Attach** (the paperclip at the left of the bar above the keyboard) › **Table** or **Table** on the block pad, or run **Insert table** in the Command Palette (on iPhone, type `>` in **Find** first).
2. Tap a cell to type in it. With a keyboard, Tab and ⇧Tab move between cells.
3. Touch and hold a cell (on the Mac, right-click it) for **Row** and **Column**: add, move, align or delete them.
4. **Edit Source** shows the table's Markdown.

## What fits in a cell

Links, **bold**, `code`, math such as $V = IR$, and small pictures:

| Picture | Formula | Note |
| --- | --- | --- |
| ![[Tomato soup.png\|80]] | $P = V \times I$ | inside a table, the `\|` of a picture's size is written with a backslash: `\|80` |

A wide table scrolls sideways rather than squeezing its columns.

## While writing

Switch this note to **Live Preview** and the tables above are edited in place: tap a cell and type, and Tab moves to the next cell.

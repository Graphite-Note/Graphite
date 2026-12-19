---
tags:
  - guide/connecting
---
# Bases

A base shows notes as a table, cards, a list, a board or a map, built from their [[Tags and properties|properties]]. It is a small `.base` file that Obsidian opens too. The examples have three:

| Base | Shows | Views |
| --- | --- | --- |
| [[Recipes.base]] | the recipes | cards with a picture of each dish, and a table sorted by time |
| [[Restaurants.base]] | the restaurants | a map, and a table sorted by rating |
| [[Reading list.base]] | the books | covers, a table grouped by status, and a list |

![[iPad - Recipes gallery.jpg|380]] ![[iPad - Reading list.jpg|380]]

*The recipes as a gallery, and the reading list's covers in the dark, on iPad.*

![[Mac - Recipes gallery, dark.jpg|620]]

*The same gallery on the Mac, in the dark appearance.*

## A base inside a note

**Copy this**

```markdown
![[Reading list.base]]
```

**What you see**

![[Reading list.base]]

`![[Restaurants.base#Map]]` shows only the view called *Map*.

## Make one

1. Choose **New** › **Base** (on the Mac, the menu of the **New Note** button › **New Base**) and name it. It starts as a table of your notes. On iPhone it first asks **What should this base show?**: the notes in a folder, the notes with a tag, the notes that have a property, or every note.
2. **View Options** › **Edit View…** chooses the **Layout** (Table, Cards, List, Kanban or Map), which properties show, the **Sort**, **Group By** and **Filters for This View**. On iPhone the base's bar has **Filter**, **Sort**, **Group** and **Columns** buttons for the same choices, each opening a small sheet; a change shows in the base at once, with Undo.
3. **New View** adds another view of the same notes; the view's name at the top switches between them.

## A gallery

Give each note a `cover` property naming a picture, choose the **Cards** layout, and set **Cover Image** to that property. The recipes do it:

```markdown
---
cover: "[[Tomato soup.png]]"
---
```

## A filter

A filter keeps only some notes. The recipes base keeps the notes tagged *recipe* in the recipes folder, so the *Recipe* template, which has the tag too, stays out:

```yaml
filters:
  and:
    - file.hasTag("recipe")
    - file.inFolder("6 Everyday examples/Recipes")
```

Next: [[Graph and map]].

## A calendar

The **Calendar** layout (**New View** › **Calendar**, or **Edit View…** › **Layout**) puts each note on the day of a date property: choose the **Start Date**, and an **End Date** for things that last several days. Switch between **Month** and **Week**, and drag a note to another day to change its date. On iPhone the month shows a mark on each busy day and the chosen day's notes below. The **Calendar Copy** feature can copy such a view into Apple Calendar: see [[Quick capture and calendar]].

## Notes that point at other notes

A property can hold links to other notes, which links two bases together: each problem set to its course, each story to its section. In a table, touch and hold a cell (on the Mac, right-click it) › **Edit "…"…** › **Link Notes…** picks the notes from a list.

**View Options** › **Add Rollup…** then adds a column that sums up those notes: how many link here, the sum, average, smallest or largest of one of their properties, or how many are ticked. For a course, that can be the number of problem sets handed in.

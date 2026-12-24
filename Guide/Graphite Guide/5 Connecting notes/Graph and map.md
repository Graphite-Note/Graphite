# Graph and map

## The graph

The graph draws every note as a dot and every link as a line. Notes that link to each other gather together, so the shape of your vault appears: here, the recipes around their restaurants, the course around its lectures, the trip in the middle.

- **Open it**: the **graph** button at the top of your files⟦ipad: , or ⇧⌘G⟧⟦mac: , View › **Graph View**, or ⇧⌘G⟧.
- **Open a note from it**: tap a dot. The note opens beside the graph, which stays open.
- **One note's neighbours**: ⟦iphone duo: **Links and Outline** ›⟧⟦ipad mac: the right sidebar's⟧ **Graph**⟦ipad mac:  (⌥⌘G)⟧ shows only the open note and what it links to.
- **Only some notes**: ⟦iphone ipad duo: touch and hold⟧⟦mac: right-click⟧ a tag in the **Tags** panel or a folder in your files › **Show in Graph**. The filter at the top of the graph takes `tag:#name` and `path:` too.
- **Colours**: the graph's **settings** › **New Group**, with a search such as `path:"6 Everyday examples/Recipes"`, gives those notes a colour.

Tags are dots too, in green. Tap one to bring its notes forward; the **#** button hides them.

## The map

A note with a `coordinates` property is a place on the map:

**Copy this**

```markdown
---
coordinates:
  - "38.7114"
  - "-9.1305"
---
```

The restaurants of the examples have one. Their base has a map view, drawn from the notes as they are now. Each marker is a note: tap one to open it.

![[Restaurants.base#Map]]

- ⟦ipad: Run **Map view: Open map view** in the Command Palette.⟧⟦iphone: Tap **Find Note**, type `>` and run **Map View**.⟧⟦duo: Tap **Commands** in the bar above the keyboard and run **Map View**.⟧⟦mac: Choose View › **Map View**.⟧
- ⟦iphone duo: **Links and Outline** › **Map**⟧⟦ipad mac: The right sidebar's **Map** panel⟧ shows the open note's places.
- The map can centre on where you are, once you allow it.

### Pick a place on the map

You do not need to know a place's coordinates. A place property has a pin button after its value: **Pick on Map…** opens a map with a search field, where a ⟦iphone ipad duo: tap⟧⟦mac: click⟧ drops the pin and a drag moves it. **Done** writes the coordinates for you.

On the map itself, a marker's menu has **Open Note**, **Icon…**, **Move Pin…**, **Copy Coordinates** and **Open in Maps**. To make a note at a spot, ⟦iphone ipad duo: touch and hold the map⟧⟦mac: right-click the map › **New Note Here**⟧, or use **New Note Here** in the map's bar, then name the note: it starts with that place. A note without a place shows **Place This Note…** there.

Next: [[Canvas]].

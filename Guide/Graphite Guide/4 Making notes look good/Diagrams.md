# Diagrams

A diagram can be written as text, in Mermaid, and Graphite draws it. Change a word and the drawing follows.

## A flowchart

**Copy this**

````markdown
```mermaid
flowchart LR
    A[Hungry?] --> B{Time to cook?}
    B -- yes --> C[Pick a recipe]
    B -- no --> D[Pick a restaurant]
    C --> E((Eat))
    D --> E
```
````

**What you see**

```mermaid
flowchart LR
    A[Hungry?] --> B{Time to cook?}
    B -- yes --> C[Pick a recipe]
    B -- no --> D[Pick a restaurant]
    C --> E((Eat))
    D --> E
```

## A timeline

```mermaid
timeline
    title The Lisbon weekend
    Friday : Train in the evening : Dinner near the river
    Saturday : Old town on foot : Tram 28 : Sunset at a viewpoint
    Sunday : Market breakfast : Train home
```

## A pie chart

```mermaid
pie title Where the trip budget went
    "Train" : 120
    "Food" : 95
    "Rooms" : 160
    "Museums" : 30
```

## A sequence

```mermaid
sequenceDiagram
    participant You
    participant Graphite
    participant iCloud
    You->>Graphite: Write a note
    Graphite->>iCloud: Save the file
    iCloud-->>Graphite: The same note on your other device
```

Graphite also draws class, state, entity relationship and Gantt diagrams, mind maps, Git graphs, user journeys, quadrant charts, XY charts and Sankey diagrams. Write the source in a code block named `mermaid`, as above.

## Your own colours

A diagram can carry its own colours, as in Obsidian: list them under `config` › `themeVariables` at the top of the diagram, between two `---` lines.

**Copy this**

````markdown
```mermaid
---
config:
  themeVariables:
    pie1: "#2a9d8f"
    pie2: "#e9c46a"
    pie3: "#f4a261"
    pie4: "#e76f51"
---
pie title Where the trip budget went
    "Train" : 120
    "Food" : 95
    "Rooms" : 160
    "Museums" : 30
```
````

**What you see**

```mermaid
---
config:
  themeVariables:
    pie1: "#2a9d8f"
    pie2: "#e9c46a"
    pie3: "#f4a261"
    pie4: "#e76f51"
---
pie title Where the trip budget went
    "Train" : 120
    "Food" : 95
    "Rooms" : 160
    "Museums" : 30
```

The same colours can be given on one line before the diagram, `%%{init: {"themeVariables": {"pie1": "#2a9d8f"}}}%%`. These are the colours Graphite reads, the same ones Obsidian's diagrams read:

| Colours | What they colour |
| --- | --- |
| `pie1` to `pie8` | the slices of a pie chart |
| `git0` to `git7` | the branches of a Git graph |
| `cScale0` to `cScale7` | the periods of a timeline, the series of a radar chart, the groups of a treemap |
| `cScale1` to `cScale8` | the branches of a mind map |
| `venn1` to `venn8` | the circles of a Venn diagram |
| `plotColorPalette` under `xyChart` | the bars and lines of an XY chart, as one list: `"#2a9d8f, #e76f51"` |

Write each colour as `#` and its hex digits. Other theme variables, such as a chart's title colour, change nothing in Obsidian's diagrams, so they change nothing here either.

## In a narrow column

A diagram wider than the column it is in is laid out again to fit it, as Obsidian lays it out: a flowchart, a timeline, a state, class or entity relationship diagram turns to run down the page, a pie chart's legend moves under the pie, a mind map becomes an outline and a user journey a column of cards. It happens by itself, ⟦iphone: on a phone⟧⟦ipad: in one side of a split and on an iPad held upright⟧⟦mac: in one side of a split and in a narrow window⟧. A diagram that still does not fit scrolls sideways.

⟦ipad mac duo: To see it, open another note beside this one with **Split Right** (see [[Library and list#Tabs and splits]]) and drag the line between them.

⟧## A theme's colours

A vault's Obsidian theme, or a CSS snippet, colours diagrams the way it does in Obsidian. Obsidian draws diagrams with its own colour variables, `--mermaid-color-1` to `--mermaid-color-8` for the series and `--mermaid-accent`, `--mermaid-line-color` and others for the rest, made from the theme's colours (`--color-blue` for the first series, `--interactive-accent` for the accent). Graphite reads the same variables, so a theme that changes them changes the diagrams in both apps. A diagram's own colours, above, still win.

This guide has a snippet to try, *Diagram colours*, switched off. Turn on **Use the Vault's Obsidian Theme** in Settings › ⟦iphone duo: Theme and Fonts⟧⟦ipad mac: Appearance⟧, then, under **CSS Snippets**, **Diagram colours**: the timeline and the first pie chart in this note take its colours. The snippet is a few lines in `.obsidian/snippets`:

```css
body {
  --mermaid-color-1: #3d5a80;
  --mermaid-color-2: #ee6c4d;
  --mermaid-color-3: #98c1d9;
  --mermaid-color-4: #81b29a;
}
```

See [[Themes and snippets]] for more on snippets.


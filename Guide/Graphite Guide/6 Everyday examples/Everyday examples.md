---
tags:
  - guide/examples
---
# Everyday examples

These folders show the kinds of things people keep in a vault, all made up for this guide. Each one links to the others, so you can see how a vault grows into something you can walk through.

| Example | What it shows | Start at |
| --- | --- | --- |
| Recipes | properties, pictures, tasks as a shopping list, a gallery base | [[Recipes]] |
| Restaurants | places on a map, ratings, a base sorted by rating | [[Restaurants]] |
| A course | lecture notes with slides, formulas, a drawing and a notebook | [[Everyday Electronics]] |
| A trip | a plan with tasks, a timeline, a map and links to restaurants | [[Lisbon weekend]] |
| A reading list | book covers, a status for each book, three views of one base | [[Reading list]] |
| A day | a daily note that ties the others together | [[2026-11-16]] |

## Dashboards

Four pages laid out as Notion pages are: a cover, an icon, columns of links with an icon before each, coloured headings, a base and folded answers. Open them in the reading view (the **pencil** button, ⌘E; on iPhone the book in the navigation bar) to see the cover and the icons. [[Building a dashboard]] makes the first one step by step, and [[Moving in from Notion]] brings your own Notion pages over in the same Markdown.

| Dashboard | What it is | Start at |
| --- | --- | --- |
| A course | lectures, labs, problem sets in a base, a formula, a checklist for the exam | [[Signals and Sound]] |
| A team's wiki | onboarding, divisions in a base, the software used, a race-day checklist | [[Solar Boat Team]] |
| A student paper's wiki | sections, how to pitch a story, the stories on a board by stage, an issue-day checklist | [[Campus Courier]] |
| A project at home | plants on a board by stage, a journal, how much soil a pot takes | [[Balcony Garden]] |

## How they connect

```mermaid
flowchart LR
    Trip[Lisbon weekend] --> Restaurants
    Restaurants --> Recipes
    Trip --> Reading[Reading list]
    Day[Daily note] --> Trip
    Day --> Course[Everyday Electronics]
    Day --> Recipes
```

Open the graph (⇧⌘G) to see the same thing drawn from the links themselves.

The trip, on iPad:

![[iPad - Lisbon weekend.jpg|420]]

> [!tip] Make them yours
> Change anything here: add a recipe you love, rate a restaurant, tick a task. This is your copy of the guide. Then make your own vault and start one of these for real.

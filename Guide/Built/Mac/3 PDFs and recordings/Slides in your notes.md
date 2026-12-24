# Slides in your notes

Notes about a lecture make more sense beside its slides, so put the slide right in the note. This is the real slide, not a picture of it. Scroll it:

![[Week 1 slides.pdf#page=2&height=380]]

It is one line of text, with the page and the height you want:

```markdown
![[Week 1 slides.pdf#page=2&height=380]]
```

**Annotate**, in its corner, writes on the slide without leaving the note.

The lecture note [[Week 1 - Voltage and current]] holds two of its slides this way.

## Link to one page

A link can open a PDF at a page: [[Week 1 slides.pdf#page=4|the slide on capacitors]]. In a PDF, **More** › **Copy Link to This Page** gives you that link, ready to paste. With the PDF open beside your note, the link turns its page and your note stays where it is.

```markdown
[[Week 1 slides.pdf#page=4|the slide on capacitors]]
```

## Put a piece of your note on a slide

It works the other way too. Drag a heading of your note onto the slide, and the slide shows that section, linked back to your note.

1. Open the note and the PDF side by side (see [[Library and list#Tabs and splits]]).
2. While reading, drag the heading onto the page. While writing, select the heading's text first, and drag that.
3. Let go where it should be. You can move it and change its size like any picture on a page.

To go back to the section, choose **Text Selection** in the markup row and click the picture.

Change the section in your note, and the slide shows the new version the next time you look at it. Rename or move the note, and the link follows. Rename the heading, and it does not: the picture then says the section can't be found. Text dragged from a paragraph or a list links just that part.

The link is a standard PDF link to Obsidian's address of the section, `obsidian://open?vault=…&file=…`, and the picture is part of the page, so other PDF apps show it too.

Next: [[Recording a lecture]].

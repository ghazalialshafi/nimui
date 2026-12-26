## Table header column with sort indicator (port of haxe.ui.components.Column).

import std/options
import ../constants/sort_direction
import ./button
import ../layouts/layout as layoutMod
import ../events/sort_event
import ../events/mouse_event
import ../events/ui_event
import ../events/event_type
export button

type
  Column* = ref object of Button
    sortField*: string
    resizable*: bool            ## the user can drag the right edge (also true when the Header says so)
    reorderable*: bool          ## the user can drag the column to another position (also true when the Header says so)
    minWidth*: float            ## smallest width a drag can give the column
    suppressClick*: bool        ## set while / right after a drag so the release does not count as a sort click
    edgeCursor*: bool           ## the pointer is on the resize edge (col-resize cursor shown)
    dragWired*: bool            ## the header's drag handlers are registered on this column
    sortDirectionVal: Option[SortDirection]

proc sortable*(self: Column): bool {.inline.} = self.hasClass("sortable")
proc `sortable=`*(self: Column, val: bool) =
  if val: self.addClass("sortable") else: self.removeClass("sortable")

proc sortDirection*(self: Column): Option[SortDirection] {.inline.} = self.sortDirectionVal
proc `sortDirection=`*(self: Column, dir: Option[SortDirection]) =
  if dir == self.sortDirectionVal: return
  self.sortDirectionVal = dir
  self.sortable = true
  self.removeClass("sort-asc")
  self.removeClass("sort-desc")
  if dir.isSome:
    case dir.get()
    of SortDirection.Ascending: self.addClass("sort-asc")
    of SortDirection.Descending: self.addClass("sort-desc")

proc newColumn*(text: string = ""): Column =
  result = Column(sortField: "", sortDirectionVal: none(SortDirection), minWidth: 24.0)
  result.setupButton(proc(): Layout = newButtonLayout(), "Column", "Button", "InteractiveComponent")
  let col = result
  col.registerEvent(EventClick, proc(e: MouseEvent) =
    if col.suppressClick: col.suppressClick = false; return      # the mouse-up of a resize / reorder drag
    if not col.sortable: return
    if col.sortDirectionVal.isNone: col.sortDirection = some(SortDirection.Ascending)
    elif col.sortDirectionVal.get() == SortDirection.Ascending: col.sortDirection = some(SortDirection.Descending)
    else: col.sortDirection = some(SortDirection.Ascending)
    var ev = newSortEvent(EventSortChanged)
    ev.direction = col.sortDirectionVal.get()
    col.dispatch(ev))
  if text.len > 0: result.text = text

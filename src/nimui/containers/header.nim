## Header container synchronizing column heights and sorting event broadcasts.

import std/options
import ./hbox
import ../components/column
import ../core/composite_builder
import ../layouts/horizontal_layout
import ../layouts/layout as layoutMod
import ../events/sort_event
import ../constants/sort_direction
import ../events/event_type
import ../events/mouse_event
import ../events/ui_event
import ../events/column_event
import ../core/screen
import ../call_later
export column_event
export horizontal_layout
export hbox

type
  Header* = ref object of HBox
    columnsResizable*: bool       ## every column can be resized by dragging its right edge
    columnsReorderable*: bool     ## every column can be dragged to another position
    dragCol: Column               # column being dragged (nil = no drag)
    dragMode: int                 # 0 none, 1 resize, 2 reorder (armed or running)
    dragStartX, dragStartW: float
    dragStarted: bool
    dragMoved: bool               # something actually changed (events at the end)
    moveL, upL: proc(e: MouseEvent) {.closure.}

  HeaderLayout* = ref object of HorizontalLayout
  HeaderBuilder* = ref object of CompositeBuilder

# --- forward declarations (auto) ---
proc newHeaderLayout*(): HeaderLayout =
  result = HeaderLayout()
  result.calcFullWidths = true
  result.roundFullWidths = true

method resizeChildren*(self: HeaderLayout)
method onComponentAdded*(self: HeaderBuilder, child: Component)
method resizeChildren*(self: HeaderLayout) =
  procCall self.HorizontalLayout.resizeChildren()
  var maxH = 0.0
  for child in self.component.childComponents:
    if child.includeInLayout and child.height() > maxH:
      maxH = child.height()
  if maxH <= 0: return

  for child in self.component.childComponents:
    if child of Column and child.includeInLayout:
      child.componentHeight = maxH

proc newHeaderBuilder*(header: Header): HeaderBuilder =
  HeaderBuilder(component: header)

const edgeZone = 6.0              # px at the right edge of a column that grab it for resizing
const dragThreshold = 4.0         # px before a press on a column body turns into a reorder drag

proc columnsOf(h: Header): seq[Column] =
  for c in h.childComponents:
    if c of Column and c.includeInLayout: result.add Column(c)

proc canResize(h: Header, col: Column): bool = col.resizable or h.columnsResizable
proc canReorder(h: Header, col: Column): bool = col.reorderable or h.columnsReorderable

proc setEdgeCursor(col: Column, on: bool) =
  if col.edgeCursor == on: return
  col.edgeCursor = on
  col.customStyle.cursor = if on: some("col-resize") else: none(string)
  col.invalidateComponentStyle()

proc endDrag(h: Header) =
  if h.dragMode == 0: return
  let col = h.dragCol
  let mode = h.dragMode
  h.dragMode = 0; h.dragCol = nil; h.dragStarted = false
  screen.instance().unregisterEvent(EventMouseMove, h.moveL)
  screen.instance().unregisterEvent(EventMouseUp, h.upL)
  if not col.isNil:
    col.removeClass("column-dragging")
    col.setEdgeCursor(false)
    if mode == 1 and h.dragMoved:
      var ev = newColumnEvent(EventColumnResized)
      ev.column = col.id; ev.width = col.width(); ev.index = h.getComponentIndex(col)
      h.dispatch(ev, ComponentRoot(col))
    # the mouse-up that ends a drag must not be taken as a click (sorting): the click comes right after this event
    if h.dragMoved or mode == 1:
      let c = col
      callLater(proc() = c.suppressClick = false)
  h.dragMoved = false

proc beginDrag(h: Header, col: Column, mode: int, startX: float) =
  h.dragCol = col; h.dragMode = mode; h.dragStartX = startX; h.dragStartW = col.width()
  h.dragStarted = false; h.dragMoved = false
  if mode == 1: col.suppressClick = true
  if h.moveL.isNil:
    h.moveL = proc(me: MouseEvent) =
      let col = h.dragCol
      if col.isNil: return
      let dx = me.screenX - h.dragStartX
      if h.dragMode == 1:
        let w = max(col.minWidth, h.dragStartW + dx)
        if abs(w - col.width()) >= 0.5:
          col.percentWidth = none(float)
          col.width = w
          h.dragMoved = true
          h.invalidateComponentLayout()
          if not h.parentComponent.isNil: h.parentComponent.invalidateComponentLayout()
          var ev = newColumnEvent(EventColumnResized)
          ev.column = col.id; ev.width = w; ev.index = h.getComponentIndex(col)
          h.dispatch(ev, ComponentRoot(col))
      elif h.dragMode == 2:
        if not h.dragStarted:
          if abs(dx) < dragThreshold: return
          h.dragStarted = true
          col.suppressClick = true
          col.addClass("column-dragging")
        # which column is under the pointer?
        let cols = h.columnsOf()
        var target = -1
        for i, c in cols:
          let cx = c.screenLeft()
          if me.screenX >= cx and me.screenX < cx + c.width(): target = i; break
        if target < 0 and cols.len > 0:
          let fx = cols[0].screenLeft()
          target = if me.screenX < fx: 0 else: cols.high
        let cur = cols.find(col)
        if target >= 0 and cur >= 0 and target != cur:
          let oldIndex = h.getComponentIndex(col)
          h.setComponentIndex(col, h.getComponentIndex(cols[target]))
          h.dragMoved = true
          h.invalidateComponentLayout()
          var ev = newColumnEvent(EventColumnMoved)
          ev.column = col.id; ev.oldIndex = oldIndex; ev.index = h.getComponentIndex(col)
          h.dispatch(ev, ComponentRoot(col))
    h.upL = proc(me: MouseEvent) = h.endDrag()
  screen.instance().registerEvent(EventMouseMove, h.moveL)
  screen.instance().registerEvent(EventMouseUp, h.upL)

proc wireColumn(h: Header, col: Column) =
  if col.dragWired: return
  col.dragWired = true
  col.claimsDrag = proc(sx, sy: float): bool =
    (h.canResize(col) and sx - col.screenLeft() >= col.width() - edgeZone) or h.canReorder(col)
  col.registerEvent(EventMouseMove, proc(e: MouseEvent) =
    if h.dragMode != 0: return
    col.setEdgeCursor(h.canResize(col) and e.localX() >= col.width() - edgeZone))
  col.registerEvent(EventMouseOut, proc(e: MouseEvent) =
    if h.dragMode == 0: col.setEdgeCursor(false))
  col.registerEvent(EventMouseDown, proc(e: MouseEvent) =
    if h.dragMode != 0: return
    if h.canResize(col) and e.localX() >= col.width() - edgeZone: h.beginDrag(col, 1, e.screenX)
    elif h.canReorder(col): h.beginDrag(col, 2, e.screenX))

method onComponentAdded*(self: HeaderBuilder, child: Component) =
  if child of Column:
    let col = Column(child)
    Header(self.component).wireColumn(col)
    col.registerEvent(EventSortChanged, proc(e: SortEvent) =
      for other in self.component.childComponents:
        if other of Column and other != col:
          Column(other).sortDirection = none(SortDirection)
      var ev = newSortEvent(EventSortChanged)
      ev.direction = e.direction
      self.component.dispatch(ev, ComponentRoot(col))
    )

proc newHeader*(): Header =
  result = Header()
  result.layoutFactory = proc(): Layout = newHeaderLayout()
  result.compositeBuilderFactory = proc(c: Component): CompositeBuilder = newHeaderBuilder(Header(c))
  result.initComponent("Header", "HBox", "Box")
  result.addTypeClasses("Header", "HBox", "Box")
  Box(result).registerBoxBehaviours()

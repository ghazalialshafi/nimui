## Multi-column table (port of haxe.ui.containers.TableView). Rows are CompoundItemRenderers built from the
## header's Columns; selection, data source and virtualisation come from ListView (as in Haxe they mirror it).

import std/[options, tables, strutils, sequtils]
import ../constants/selection_mode
import ../constants/sort_direction
import ../core/component
export component
import ../core/item_renderer
import ../core/composite_builder
import ../components/column
import ../components/label
import ../containers/header
import ../containers/hbox
import ../containers/box
import ../containers/scroll_view
import ../containers/list_view
import ../layouts/layout as layoutMod
import ../layouts/vertical_virtual_layout
import ../layouts/horizontal_layout
import ../data/data_source
import ../data/array_data_source
import ../geom/rectangle
import ../geom/size as geomSize
import ../util/variant
import ../events/ui_event
import ../events/sort_event
import ../events/mouse_event
import ../behaviours/behaviour
import ../behaviours/data_behaviour
export vertical_virtual_layout, list_view, header, column

type
  CompoundItemRenderer* = ref object of ItemRenderer

  TableView* = ref object of ListView
    headerComp*: Header
    cellIds: seq[seq[string]]      ## ids found inside each <item-renderer> cell template (lazy)

  TableViewLayout* = ref object of VerticalVirtualLayout
  TableViewBuilder* = ref object of ListViewBuilder

proc newCompoundItemRenderer*(): CompoundItemRenderer =
  result = CompoundItemRenderer(autoRegisterInteractiveEvents: true, itemIndex: -1, allowLayoutProperties: true)   # Haxe ItemRenderer defaults
  result.layoutFactory = proc(): Layout = newHorizontalLayout()
  result.initComponent("CompoundItemRenderer", "ItemRenderer", "Box")
  result.addTypeClasses("CompoundItemRenderer", "ItemRenderer", "Box")
  Box(result).registerBoxBehaviours()
  result.removeClass("itemrenderer")

method validateComponentData*(self: CompoundItemRenderer) =
  procCall self.ItemRenderer.validateComponentData()
  for c in self.childComponents:
    if c of ItemRenderer: ItemRenderer(c).data = self.itemData

proc header*(self: TableView): Header = self.headerComp

proc columns*(self: TableView): seq[Column] =
  if self.headerComp.isNil: return @[]
  for c in self.headerComp.childComponents:
    if c of Column: result.add Column(c)

# ------------------------------------------------------------------ rows
proc collectIds(c: Component, ids: var seq[string]) =
  if c.id.len > 0: ids.add c.id
  for ch in c.childComponents: collectIds(ch, ids)

proc templateFor(self: TableView, colId: string): proc(): ItemRenderer {.closure.} =
  ## Haxe fillExistingRenderer: a cell template matches a column by its own id or by any inner component id
  let tpls = cellTemplates(self)
  if tpls.len == 0: return nil
  while self.cellIds.len < tpls.len:
    var ids: seq[string]
    collectIds(tpls[self.cellIds.len](), ids)
    self.cellIds.add ids
  for i, ids in self.cellIds:
    if colId in ids: return tpls[i]
  nil

proc buildRow(self: TableView): ItemRenderer =
  let r = newCompoundItemRenderer()
  for col in self.columns():
    if col.id.len == 0: continue
    let tpl = self.templateFor(col.id)
    if not tpl.isNil:
      let cr = tpl()
      if cr.id.len == 0: cr.id = col.id & "Renderer"
      cr.addClass("column-" & col.id)
      discard r.addComponent(cr)
      continue
    let cr = newItemRenderer()
    cr.id = col.id & "Renderer"
    cr.addClass("column-" & col.id)
    let lbl = newLabel()
    lbl.id = col.id
    lbl.percentWidth = some(100.0)
    lbl.verticalAlign = "center"
    lbl.getTextDisplay().displayData.wordWrap = false   # grid cells are one clipped line (long values used to wrap into huge rows)
    lbl.customStyle.clip = some(true)
    discard cr.addComponent(lbl)
    discard r.addComponent(cr)
  r

proc tableLayout(self: TableView): TableViewLayout =
  if self.layout of TableViewLayout: TableViewLayout(self.layout) else: nil

# ---------------------------------------------------------------- columns (resize / reorder), also from code
proc columnIds*(self: TableView): seq[string] =
  ## the column ids in their current order (store it to restore a user's arrangement)
  for c in self.columns(): result.add c.id

proc columnWidth*(self: TableView, id: string): float =
  for c in self.columns():
    if c.id == id: return c.width()
  -1.0

proc setColumnWidth*(self: TableView, id: string, width: float) =
  ## fixed width in px (a percent width is dropped); respects Column.minWidth
  for c in self.columns():
    if c.id == id:
      c.percentWidth = none(float)
      c.width = max(c.minWidth, width)
      self.headerComp.invalidateComponentLayout()
      self.invalidateComponentLayout()
      return

proc rebuildRows*(self: TableView)

proc moveColumn*(self: TableView, id: string, toIndex: int) =
  ## moves the column to position `toIndex` among the columns (rows are rebuilt)
  let cols = self.columns()
  var from0 = -1
  for i, c in cols:
    if c.id == id: from0 = i
  if from0 < 0 or cols.len == 0: return
  let to0 = clamp(toIndex, 0, cols.high)
  if to0 == from0: return
  let h = self.headerComp
  h.setComponentIndex(cols[from0], h.getComponentIndex(cols[to0]))
  h.invalidateComponentLayout()
  self.rebuildRows()
  var ev = newColumnEvent(EventColumnMoved)
  ev.column = id; ev.oldIndex = from0; ev.index = to0
  self.dispatch(ev)

proc setColumnOrder*(self: TableView, ids: openArray[string]) =
  ## applies a stored order (unknown ids ignored, columns not listed keep their relative order at the end)
  var i = 0
  for id in ids:
    if id in self.columnIds(): self.moveColumn(id, i); inc i

proc rebuildRows*(self: TableView) =
  ## columns changed: drop every row so the layout recreates them from the new header
  let lay = self.tableLayout()
  if not lay.isNil:
    lay.rendererPool = @[]
    let cont = lay.contents()
    if not cont.isNil:
      for ch in cont.childComponents.toSeq: discard cont.removeComponent(ch, dispose = false)
  self.invalidateComponentLayout()

# ------------------------------------------------------------------ layout
method verticalConstraintModifier*(self: TableViewLayout): float =
  let tv = TableView(self.component)
  if tv.headerComp.isNil: 0.0 else: tv.headerComp.height()

method resizeChildren*(self: TableViewLayout) =
  if TableView(self.component).headerComp.isNil: return
  procCall self.VerticalVirtualLayout.resizeChildren()

method repositionChildren*(self: TableViewLayout) =
  let tv = TableView(self.component)
  let header = tv.headerComp
  if header.isNil: return
  procCall self.VerticalVirtualLayout.repositionChildren()
  header.left = self.paddingLeft() + self.borderSize()
  header.top = self.paddingTop() + self.borderSize()
  let vscroll = findComponent[Component](tv, "", false)
  var hasV = false
  for c in tv.childComponents:
    if c.nodeName == "verticalscroll" and not c.hidden: hasV = true
  if hasV: header.addClass("scrolling") else: header.removeClass("scrolling")
  let cont = self.contents()
  if cont.isNil: return
  let cols = tv.columns()
  for row in cont.childComponents:
    for ci, col in cols:
      if col.id.len == 0: continue
      var cell = findComponent[Component](row, col.id, recursive = true)
      while not cell.isNil and cell != row and not (cell of ItemRenderer): cell = cell.parentComponent
      if cell.isNil or cell == row: continue
      cell.percentWidth = none(float)
      let isLast = ci == cols.high
      cell.width = if isLast: col.width() else: col.width() - row.layout.horizontalSpacing()
  let modifier = if header.height() > 0: 1.0 else: 0.0
  cont.left = self.paddingLeft() + self.borderSize()
  cont.top = header.top + header.height() - modifier
  cont.width = header.width()
  let usable = self.usableSize()
  cont.componentClipRect = newRectangle(tv.hscrollPos(), 0.0, usable.width,
                                        max(0.0, usable.height - header.height() + modifier))
  header.componentClipRect = newRectangle(tv.hscrollPos(), 1.0, usable.width, header.height())

method calcAutoSize*(self: TableViewLayout, exclusions: seq[Component] = @[]): Size =
  result = procCall self.VerticalVirtualLayout.calcAutoSize(exclusions)
  result.height += 1

# ------------------------------------------------------------------ builder
proc compare(a, b: Variant, field: string): int =
  let va = if a.isObject and a.hasField(field): a.getField(field) else: a
  let vb = if b.isObject and b.hasField(field): b.getField(field) else: b
  let sa = va.toString()
  let sb = vb.toString()
  try: cmp(parseFloat(sa), parseFloat(sb))
  except ValueError: cmp(sa.toLowerAscii(), sb.toLowerAscii())

method create*(self: TableViewBuilder) =
  procCall self.ListViewBuilder.create()
  let tv = TableView(self.component)
  self.verticalConstraint = proc(): float = (if tv.headerComp.isNil: 0.0 else: tv.headerComp.height())
  if not self.contents.isNil: self.contents.addClass("tableview-contents")

method addComponent*(self: TableViewBuilder, child: Component): Component =
  let tv = TableView(self.component)
  if child of Header:
    let h = Header(child)
    tv.headerComp = h
    h.registerEvent(EventComponentAdded, proc(e: UIEvent) = tv.rebuildRows())
    h.registerEvent(EventColumnMoved, proc(e: ColumnEvent) =       # the user dragged a column: rows follow, apps are told
      tv.rebuildRows()
      tv.dispatch(e))
    h.registerEvent(EventColumnResized, proc(e: ColumnEvent) =
      tv.invalidateComponentLayout()
      tv.dispatch(e))
    h.registerEvent(EventSortChanged, proc(e: SortEvent) =
      tv.dispatch(e)
      if not e.canceled:
        let col = Column(e.target)
        let field = if col.sortField.len > 0: col.sortField else: col.id
        let ds = tv.dataSource()
        if not ds.isNil:
          ds.sort(proc(a, b: Variant, dir: SortDirection): int =
            let r = compare(a, b, field)
            if dir == SortDirection.Ascending: r else: -r, e.direction))
    return procCall self.CompositeBuilder.addComponent(child)
  procCall self.ListViewBuilder.addComponent(child)

method removeComponent*(self: TableViewBuilder, child: Component, dispose: bool = true, invalidate: bool = true): Component =
  if child of Header:
    TableView(self.component).headerComp = nil
    return nil
  procCall self.ListViewBuilder.removeComponent(child, dispose, invalidate)

# ------------------------------------------------------------------ constructor / API
proc newTableView*(): TableView =
  result = TableView()
  result.disallowHybrid = true
  result.actionHScrollStep = 10.0
  result.setupListView(proc(): Layout =
                         let l = TableViewLayout()
                         l.initVirtualLayout()
                         l,
                       proc(c: Component): CompositeBuilder = TableViewBuilder(component: c, contents: nil, contentsLayoutName: "absolute"),
                       "TableView", "ScrollView", "InteractiveComponent")
  let tv = result
  let lay = TableViewLayout(tv.layout)
  lay.rendererFactory = proc(): ItemRenderer = tv.buildRow()

proc addColumn*(self: TableView, text: string): Column =
  if self.headerComp.isNil:
    let h = newHeader()
    discard self.addComponent(h)
  result = newColumn(text)
  result.id = text.replace(" ", "_").replace("*", "")   # Haxe AddColumn
  discard self.headerComp.addComponent(result)
  self.rebuildRows()

proc removeColumn*(self: TableView, text: string) =
  if self.headerComp.isNil: return
  let c = findComponent[Column](self.headerComp, text, false)
  if not c.isNil:
    discard self.headerComp.removeComponent(c)
    self.rebuildRows()

proc clearContents*(self: TableView, clearHeader: bool = false) =
  ## Haxe ClearTable: removes the rendered rows only (the data source is untouched);
  ## clearHeader also drops the cell templates and the header itself.
  if clearHeader:
    setRendererTemplate(self, nil)
    self.cellIds = @[]
    clearCellTemplates(self)
    if not self.headerComp.isNil:
      let h = self.headerComp
      h.removeAllComponents()
      discard self.removeComponent(h)
      self.headerComp = nil
  self.rebuildRows()

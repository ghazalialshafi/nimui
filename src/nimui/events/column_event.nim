## Table column resized / moved by the user (or by moveColumn / setColumnWidth).
import ./ui_event
import ./event_type
export ui_event

type
  ColumnEvent* = ref object of UIEvent
    column*: string          ## id of the column
    index*: int              ## new position
    oldIndex*: int           ## previous position (moves)
    width*: float            ## new width (resizes)

proc newColumnEvent*(eventType: EventType[ColumnEvent]): ColumnEvent =
  ColumnEvent(`type`: string(eventType))

method clone*(self: ColumnEvent): UIEvent =
  let c = newColumnEvent(eventType[ColumnEvent](self.`type`))
  c.targetRef = self.targetRef
  c.bubble = self.bubble
  c.column = self.column; c.index = self.index; c.oldIndex = self.oldIndex; c.width = self.width
  c

let
  EventColumnResized* = eventType[ColumnEvent]("columnresized")
  EventColumnMoved*   = eventType[ColumnEvent]("columnmoved")

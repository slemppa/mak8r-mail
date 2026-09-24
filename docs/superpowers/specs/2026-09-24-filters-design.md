# Notion-style filters and saved views

## Goal

A chip bar above the mail list narrows the open view without typing Gmail search syntax. The result
can be saved as a view, which appears in the sidebar under Näkymät. Mac first; the model is shared, so
iPhone shows saved views as ordinary views and gets the chip bar later.

Modelled on Notion databases (chip row, popover with operator + value, "Tallenna"/"Palauta" for a
changed saved view) and Notion Mail's filter properties (From, To/Cc, Subject, Date, Attachment,
Unread/Read, Calendar event).

## Model (MailCore)

- `MailFilter { kind, negated }`. Kinds:
  - text: `from`, `to` (To+Cc), `subject`, `contains`
  - `date(DateRange)`: last 7 days, 30 days, 1 year, or custom after/before
  - `attachment(AttachmentType?)`: any, PDF, image, Office document
  - toggles: `unread`, `read`, `starred`, `important`, `calendarInvite`
- Each filter compiles to one Gmail term; `negated` prefixes `-`. Filters combine with AND.
  `MailFilter.query(_ filters:)` is a pure function.
- `MailView.filters: [MailFilter]`, default empty; files without it still decode.
  Effective query = `query` + compiled filters.

## Store

- `draftFilters` holds the open view's filters while editing; starts from the view's saved filters.
  Changing them reloads the list. `filtersChanged` compares with the saved filters.
- `saveFilters()` writes them into the open view; `resetFilters()` restores the saved ones;
  `saveFiltersAsView(name:)` creates a new view with the same base query and the draft filters.
- Search works as today; the chip bar applies on top of views, not searches.

## Mac UI

- Filter bar under the title row: chips `Lähettäjä: matti ▾ ×`, `+ Suodatin` menu. Clicking a chip opens
  a popover (on / ei ole, value). When the chips differ from the saved view: `Palauta` and
  `Tallenna` (menu: update this view / save as new view).
- Sidebar: `+` next to Näkymät creates a view; right-click a view: rename, icon, duplicate, delete;
  drag to reorder.

## Phases

1. Model + query compiler + tests
2. Store: draft filters, save/reset/save as new + tests
3. Mac filter bar
4. Sidebar: +, context menu, reorder
5. Verify, install, merge to main

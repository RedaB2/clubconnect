# Forms and secondary screens

Every form outside sign-in follows the same style. [Signing in](sign-in.md) sets the tokens, spacing, motion and copy. This page covers what the other screens add. The code is in `Account/AccountPage.swift` and `Account/AccountControls.swift`.

## The page

`AccountPage` is a leading column at most 480 wide: title in `BrandTypography.largeTitle`, one sentence under it, the content, then the main button.

- The button sits above the keyboard. At accessibility sizes, and on an iPhone on its side, it scrolls with the content instead.
- The bar is solid `canvas`, so a scrolled form never shows through Cancel. It draws no title, because the page has its own. `navigationTitle` still names the page for the next screen's back button.
- Very large text shrinks the title just enough to keep its longest word on one line.
- The page scrolls to whatever needs attention. When the field and its reply can't both fit, the field wins. A problem further up never moves the page away from the field in use.
- Colors come from `brandTheme`. Put `.brandScope(club)` around a sheet about one club.

## The parts

| Part | Use |
| --- | --- |
| `AccountTextField` | A field with a label that stays when it is filled. `lines:` makes it grow |
| `AccountMenuField`, `AccountDateField` | A choice from a list, or the system's date and time pickers, in the same shell |
| `AccountLabeled` | The label, detail and reply around any other control |
| `.accountShell()` | The field's shape around a toggle, color well or row |
| `.accountCard()`, `AccountClubCard` | Content that isn't a field |
| `AccountRowLabel` | A row that opens another page |
| `AccountHeading`, `AccountNote` | A group's title, and the small print below it |

## Saying what is missing

The main button is never dimmed. A form lists its `AccountNeed`s in order. Tapping the button early shows the first one under its field and moves the focus there. The reply goes once that need is met.

- A need that more typing can't fix, such as text over its limit, is `isPressing` and shows at once.
- Never shorten what someone typed or pasted to make it valid. Say what is wrong with it.
- One reply at a time. When the server refuses, its sentence appears at the end of the page.
- No system red on the page. Buttons in system confirmation dialogs keep it.

## Asking first

Removing someone, handing over a club, closing one and leaving a role all ask first. Attach the dialog to the button that opens it, because iPad points at whatever the dialog is attached to. In a list of people only the button acts, never the row.

What someone can do about another person, such as report, block or remove them, is a card of `AccountTextAction`s at the end of that person’s profile. When something can’t be undone, the question says what is deleted and whether the other person is told. `BlockedNotice` takes the place of the message field and the Message button.

## Reminders

A reminder is a card in the feed. It never covers navigation or tabs. The club leadership card lists every club that needs an answer, whichever club is selected.

## No connection, no camera

- `ReconnectView` uses Welcome's layout with one main button, **Try again**. The saved member pass and signing out stay below it. Trying again and signing out wait for each other, and each shows its progress. Problems are replies, never an alert on top.
- `OpeningView` keeps room for **Show member pass**, so nothing moves when it appears.
- The scanner always offers **Type the code**, which returns to the code field with the keyboard up. **Open Settings** appears only when camera access is off.

## Screenshots

The people and clubs are fictional. The iPhone is a 17e.

| Screens | |
| --- | --- |
| Reminder, Club ownership, Organizer invitation, no connection, Add admin, camera off | ![Six secondary screens on iPhone](forms-screens.jpg) |
| New club, poll, announcement and event, check-in, join | ![Six forms on iPhone](forms-create.jpg) |
| Edit profile, Edit club, Club leadership, removing an admin, an ownership offer, alumni request | ![Six editing screens on iPhone](forms-edit.jpg) |
| Dark mode | ![Six screens in dark mode](forms-dark.jpg) |
| Accessibility text size | ![Six screens with very large text](forms-large-text.jpg) |
| iPad | ![Four screens on iPad](forms-ipad.jpg) |
| Report, block, unblock, a direct message’s menu, a conversation with someone blocked | ![Six blocking screens on iPhone](member-blocking.jpg) |
| Leaving, removed members, a blocked member for an organizer, RSVP count and list | ![Six member screens on iPhone](member-leaving.jpg) |
| The same in dark mode at the largest text size | ![Five member screens with very large text in dark mode](member-dark-large.jpg) |
| The same on iPad | ![Four member screens on iPad](member-ipad.jpg) |
| A vote that wasn’t saved, and a long club name on iPad Pro and iPad mini | ![Small fixes on iPhone and iPad](small-fixes.jpg) |

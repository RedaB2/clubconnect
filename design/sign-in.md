# Signing in

You type your email, CampuSync answers, and six digits let you in. Three screens: **Welcome**, **Code**, **Profile**. The separate email screen and the student, alum and sign-in buttons are gone.

| | |
| --- | --- |
| ![Welcome](sign-in-welcome.png) | ![USC address](sign-in-email.png) |
| ![Alum with a club link](sign-in-alum-link.png) | ![Code](sign-in-code.png) |
| ![Code, dark](sign-in-code-dark.png) | ![Every code state](sign-in-code-states.png) |
| ![Profile](sign-in-profile.png) | ![Small iPhone](sign-in-small-phone.png) |

![iPad](sign-in-ipad.png)

The mockups fix layout, copy and color. The keyboards and status bars in them are stand-ins for the system's.

## The three ideas

1. **One field, no choosing.** The address already decides the route: `PilotAuth.isAlumniAccount` is "not @usc.edu", and new and returning members make the same request. So we ask for the email and say what it means, instead of asking people to classify themselves first.
2. **CampuSync replies.** Every hint, status and error is one message bubble directly under the field, shaped like a received message in Messages. It is where an alum learns what "alum" means, at the moment it applies to them.
3. **The code becomes the app.** On the sixth digit the cells slide together into one bar. If the code is right, the bar folds into the app icon. If it is wrong, it springs back apart.

## Alignment rule

**Everything starts at the same leading edge, 24 pt in. Fields, buttons, photo and cards also end at the same trailing edge.** Only a label inside a full-width button and a digit inside its cell are centered. System navigation bar items keep their system position.

`FirstRunIntroduction` comes right before this flow and is centered today, so it follows the rule too: wordmark and heading become leading, with leading multiline text. The native page dots stay centered. Remove its 4 pt top padding so the wordmark does not move between the introduction and Welcome.

## Tokens

All colors come from `BrandTheme.application`. No red: an error is carried by icon, words and motion.

| Use | Value |
| --- | --- |
| Page | `canvas` |
| Field, empty cell, bubble, card | `surface` |
| Filled cell, error bubble | `wash` |
| Main button, focus ring, checking bar, icon tile | `accent`, content in `BrandTheme.label(on: accent)` |
| Text / supporting text / placeholder and countdown | `ink` / `ink` 0.76 / `ink` 0.63 |
| Resting stroke | `ink` 0.2, 1 pt |
| Focus stroke | `accent`, 2 pt |

| Text | Style |
| --- | --- |
| Welcome title | `BrandTypography.fixed`, 41 scaled with `.largeTitle`, at most 54, tracking -0.9. From iOS 26 its line height is 1.07, so two lines read as one shape |
| Code and Profile titles | `BrandTypography.largeTitle` (34), tracking -0.6 |
| Section heading | `BrandTypography.title3` |
| Code digit | `BrandTypography.fixed`, 30 scaled with `.title`, at most 40 |
| Field, body | `.body` |
| Button, text action | `.body.weight(.semibold)` |
| Bubble | `.subheadline`; its lead sentence `.semibold` in `ink` |

Spacing: title to field 20, field to bubble 8, bubble to button 20, button to secondary action 10. Radii: photo 28, profile card 22, cell 18, field and button 28 (a capsule at 56 pt that stays a rounded rectangle when the text grows). Cards, cells and the photo are continuous. Fields and buttons are circular, so their ends are true half circles at 56 pt; a continuous corner of the same radius looks slightly flat there.

## Components

These are in `Account/AccountControls.swift`. The rest of the app uses them too; see [Forms and secondary screens](forms.md).

**`AccountField`** · Text field, minimum height 56, 20 pt horizontal padding, `surface` fill, resting stroke, focus stroke. No `.roundedBorder`. The whole shape takes the tap. A menu variant has the same shell with a trailing `chevron.up.chevron.down` in `accent`.

**`AccountAction`** (restyle the existing one) · Full width, minimum height 56, radius 28, `accent` fill, no arrow. Pressed: scale 0.98 and opacity 0.9. Busy: a small `ProgressView` before the busy label, and further taps are ignored. The introduction uses this too, so remove its arrow on Next.
In this flow it is never dimmed. Tapping it early moves focus to whatever is missing and the reply says what that is.

**`AccountReply`** · Bubble hugging its text, padding 14 × 10, corners 5 top leading and 19 elsewhere. Kinds: `hint`, `progress` (both `surface`) and `problem` (`wash`, with a leading `exclamationmark.circle.fill` in `accent`). One at a time.

**`AccountCodeField`** · Described under Code.

**`AccountTextAction`** · Leading semibold text in `accent`, minimum height 44, no container.

## Welcome

Top to bottom: wordmark row (44 high, `AccountWordmark`), 5 pt, photo, title 24 pt below as you see it (10 pt of padding, the font’s own leading is the rest), field, reply, main button, secondary action, 12 pt above the safe area.

**Photo.** `CampusWelcome` as an inset card. It takes the height the form leaves, from 160 to 420. Fill the frame and place the crop at 22% of the horizontal overflow and 40% of the vertical, which keeps three whole faces in view. Decorative, hidden from VoiceOver.

**Field.** Placeholder "Your email". `.emailAddress` keyboard and content type, no capitalization or autocorrection, Go key submits.

**Secondary action.** One slot, never two actions. It shows the sample community until the address is valid, then "I already have a code".
- Sample: portraits of Noor, Omar and Lina at 32 pt, overlapping by 9 with a 2 pt `canvas` ring, 11 pt gap, then "Explore the sample community" in `ink`. They are the people you meet inside it.

**Copy**

| Situation | Title |
| --- | --- |
| Ordinary visit | Find your people at USC. |
| Club or event link | Join MENASA. |
| Alumni club link | Welcome back to MENASA. |
| Link to a club whose name isn’t known before sign-in | Join your club. / Welcome back to your club. |

| Situation | Reply under the field |
| --- | --- |
| Nothing typed yet | Students, use **@usc.edu**. Alumni, any email. |
| Alumni link, nothing typed | Use any email. MENASA’s organizers approve you before you see members and events. |
| `@usc.edu` | **That’s USC.** You can join a club right away. |
| Any other address | **You’re coming in as an alum.** Each club’s organizers approve you first. Still a student? Use your @usc.edu email. |
| Any other address, club link | **You’re coming in as an alum.** MENASA’s organizers approve you first. Still a student? Use your @usc.edu email. |
| Button tapped with nothing typed | Type your email first. |
| Button tapped with an unfinished address | That address looks unfinished. |
| Request failed | The error's own sentence |

A tap on `name@usc.ed`, or any other start of `usc.edu`, counts as an unfinished address. A request that has started always finishes, because its email may already be out. Editing the address only means its answer no longer opens Code or shows an error. Each address keeps its own 60-second cooldown; asking for the same one again within it goes to Code without sending a second email.

Main button: **Email me a code**, busy **Sending…**. Sample invitation: the sample action reads "Open sample invitation".

**When the reply changes.** Wait for 0.4 s without typing and a valid address. Keep the hint while the domain is still a prefix of `usc.edu`, so `usc.ed` never flashes the alum reply. `alumni.usc.edu` is an alum address, as in `PilotAuth`.

**A USC address on an alumni link** is accepted and shows the USC reply. Nothing is blocked.

**Keyboard up.** The photo collapses to zero height and fades, so the title moves up under the wordmark. The main button and secondary action sit in a bottom `safeAreaInset` with a `canvas` background, 4 pt above the keyboard. When less than 430 pt is visible (iPhone SE), hide the wordmark and use the 34 pt title. An iPhone on its side gets the two columns below and the same short form.

An alumni link lands here directly. It does not raise the keyboard, so the title and reply can be read first. If a link arrives while someone is on Code, leave them there.

## Code

Pushed on the navigation stack with an empty title, so the system back button and swipe work. The number pad is up on arrival.

- Title: **Check your email.**
- Body, 8 pt below: Enter the six digits we sent to **name@usc.edu**. The address wraps wherever it has to, never with an added hyphen, and is selectable. The same sentence serves "I already have a code".
- Cells, 26 pt below. Reply, 12 pt below the cells. Then the two text actions.

**The field.** One real `UITextField` lies across all six cells with clear text and a clear tint: `.oneTimeCode`, `.numberPad`, identifier `account-otp`. SwiftUI’s `TextField` is one line tall and moves its caret to wherever it is touched, so a tap on the first cell would put the next digit there. This one fills the cells and keeps its caret at the end. Do not hide it with opacity 0, which breaks autofill and paste. Keep only digits and only the first six. A pasted message gives up its six-digit code and replaces whatever was typed. Six digits in a row win, then six with spaces or hyphens between them, so a date or “10 minutes” in the message is not taken for the code.

On iPad use `.numbersAndPunctuation`, here and for the graduation year. iPad shows the number pad in a popover that covers the first cells and both actions. The cells draw what it holds, ignore touches and are hidden from VoiceOver.

**The cells.** Equal widths, 8 pt apart, 64 high (minimum, grows with the digit). Always left to right, in every language.

| State | Cells | Reply | Below |
| --- | --- | --- | --- |
| Waiting | First cell has the focus stroke and a 2 × 30 caret in `accent` | None | Countdown, different address |
| Typing | Filled cells: `wash`, no stroke. The next cell has the focus stroke | None | Same |
| Checking, starts by itself on the sixth digit | Gaps close, cells narrow to 42 each and become one `accent` bar, 252 wide, held at the leading edge | Getting you in sync… | Both actions hidden, back disabled |
| Wrong or expired | Springs apart, shakes, clears, focus returns to the first cell | **That code didn’t work.** Use the newest email, or send a new code. | "Send a new code" as soon as the cooldown ends |
| Too many attempts | Clears | **Too many tries.** Wait a minute, then try again. | Same |
| No connection or server error | Springs apart, digits stay | **Couldn’t reach CampuSync.** Your code is still here. | A main button, **Try again** |
| Any other refusal | Springs apart, digits stay | The error's own sentence | Same button |
| New code sent | Clears | **New code sent.** Only the newest one works. | Countdown restarts |
| Right | Bar folds into an 88 pt icon tile, radius 24: `accent` fill, C in `wash`, S in the label color, mark at 58 | None | Nothing |

The error reply disappears when the next digit is typed. The refused digits shake on screen while the field behind them is already empty, so nobody has to wait for the motion to end; the next digit stops it. When the keyboard leaves little room, the reply and **Try again** scroll into view.

**Resend** reads "Send a new code in 42s" in placeholder ink while cooling down and "Send a new code" in `accent` after. After "I already have a code" there is no cooldown. While a new code is being sent the cells take no digits and nothing is checked, because the old code is about to stop working. If sending fails, the digits are still there. **Use a different address** goes back with the address still in the field and focused. Focus it once the pop has finished, or the button ends up behind the keyboard.

**Success.** The title changes to **You’re in.**, the body to "**name@usc.edu** is verified.", and the keyboard leaves. `ClubStore.verifyCode` sets `phase = .loading` right after verification, which would remove this screen. Give it an `onVerified: () async -> Void` step between `auth.verifyCode` and `enterVerifiedSession()`, and play the 0.8 s moment there. That is the only added wait.

## Profile

Replace the `Form` with the same leading column. No navigation title; the Account menu stays top right.

1. Title: **Introduce yourself.** When completing an existing profile: **Finish your profile.**
2. Body: "This is how clubmates will see you." Alum: "This is how organizers and clubmates will see you."
3. A live `DirectoryPersonRow` built from the draft, in a `surface` card: 54 pt portrait, padding 18 × 16 as you see it (the row brings 4 pt of its own). Initials appear as the name is typed and the line below becomes "Junior" or "Class of 2022". Before any typing: the person glyph and "Your name" in placeholder ink.
4. `AccountField` "Your name", 20 pt below.
5. Heading, 26 pt below: **When do you graduate?** Alum: **When did you graduate?**
6. Term menu ("Term") and year field ("Year", number pad) side by side, 10 pt apart.
7. Class standing menu ("Class standing"), only for a current student, sliding in 10 pt below and scrolling into view.
8. Reply, only when something needs saying.
9. Main button in the bottom `safeAreaInset`, or after the content on an iPhone on its side: **Pick your first club**, alum **Find your clubs**, completing **Save profile**. Busy: **Saving…**

The missing field gets the focus and the reply scrolls into view. At accessibility sizes, or on an iPhone on its side, both may not fit; then the field stays in view.

| Needs saying | Reply |
| --- | --- |
| Name missing | Add your name first. |
| Name over 100 characters | Use a name of up to 100 characters. |
| Term or year missing | Add your graduation term and year. |
| Standing missing | Choose your class standing. |
| Year out of range | Enter a year between 1900 and 2038. (use `validYears`) |
| Alum with a future graduation | Alumni profiles need a graduation that has already passed. Still a student? Sign out and use your @usc.edu email. |

**Pick your first club** follows the same pattern: that title at 34, body "Members of the club you join can see your profile.", then one `surface` card per club (radius 22, padding 16, 42 pt mark, name, full name). The chosen card has a 2 pt `accent` stroke and `checkmark.circle.fill`, like a chosen poll answer. "Start a new club" is the last card for current students and opens an `AccountField` in place. Button: **Join MENASA** or **Create club**. Tapped early, it replies **Choose a club first.**, **Name your club first.** or **Use a club name of up to 60 characters.** Logic is unchanged.

## Motion and haptics

| Moment | Motion | Reduce Motion |
| --- | --- | --- |
| Welcome appears | Photo settles from scale 1.06 to 1 inside its frame, ease out 0.9 s, once. It continues the launch zoom | None |
| Keyboard focus | Photo collapses, title rises, `.smooth(duration: 0.35)` | Fade 0.2 s |
| Reply changes | New bubble from scale 0.94 at its top leading corner, `.spring(duration: 0.35, bounce: 0.25)` | Fade 0.15 s |
| Digit lands | Digit from scale 0.6, `.spring(duration: 0.25, bounce: 0.35)`. Pasted digits follow each other by 0.03 s | Appears |
| Checking | Cells close up, `.spring(duration: 0.4, bounce: 0.15)`. Then digits dip to 0.55 opacity in a wave, 1.1 s a pass | Color change only, no wave |
| Wrong | Cells reopen with the same spring, then three swings of 8 pt over 0.36 s | No shake; the reply fades in |
| Right | Digits fade 0.12 s, bar folds to the tile, `.spring(duration: 0.45, bounce: 0.3)`, mark scales in from 0.7. Hold to 0.8 s in total | Crossfade to the tile, same hold |

Show Checking for at least 0.4 s so a fast answer does not flicker.

Haptics with `.sensoryFeedback`: `.impact(weight: .light)` when checking starts, `.success` when right, `.error` when wrong. Nothing per keystroke.

## Accessibility

- **VoiceOver.** Titles are headers. The email field is "Email address", with the current reply as its hint. The code field is "Six-digit code". Announce a reply when its kind changes, never per keystroke. Announce "You’re in." on success. Move focus to the title on Code and Profile.
- **Dynamic Type.** At accessibility sizes: the photo is 120 high at rest, the portraits beside the sample action are hidden, term and year stack, and the main button leaves the bottom inset and scrolls with the content. The focused field scrolls into view and the Go key submits; the button would push the field off the screen at these sizes. Cells keep their width and grow in height.
- **Increase Contrast.** Resting strokes become `ink` 0.7, supporting and placeholder text become `ink`, bubbles gain a 1 pt stroke. `accent` adjusts itself.
- **Differentiate Without Color.** The active cell has a caret and a thicker stroke, a problem has an icon, and a chosen club has a checkmark.
- Measured contrast in both appearances is at least 4.7:1 for text; button labels are at least 6.5:1.

## iPad

At 740 pt or wider, in landscape and below accessibility sizes: photo card in the leading half, inset 24, with its crop centered vertically; form in a 440 pt column centered in the other half. The photo stays when the keyboard appears, and its top clears the status bar. In the introduction the heading, wordmark and button share one leading edge and the button is at most 360 wide. Otherwise: the iPhone layout in a centered column at most 480 wide, everything inside it still leading.

## Accessibility identifiers

**Keep:** `explore-demo`, `account-email`, `account-otp`, `onboarding-name`, `graduation-term-picker`, `graduation-year-input`, `standing-picker`, `onboarding-continue`, `onboarding-join`.

**Remove:**

| Identifier | Why | In tests |
| --- | --- | --- |
| `usc-sign-in` | The address decides | Wait for `account-email` and type |
| `alumni-sign-up` | The address decides | Same |
| `returning-sign-in` | Same field for new and returning | Same; `account-email` also proves Welcome is showing |

**Add:** `account-send-code` (main button), `account-reply` (the bubble), `account-retry` (Try again).

The button labels "I already have a code" and "Use a different address" are unchanged. "Verify email" is gone because the sixth digit submits; tests stop tapping it. Checks that a button is disabled become checks for the reply text. Affected: `OnboardingTests`, `FirstRunTests`, `LoopbackService`, `OfflinePassTests`, `LeadershipTests`, `OwnershipTransferIntegrationTests` and `ReviewerAccessTests`.

## Outside these screens

"Link" also has to leave `supabase/templates/sign-in.html`, the `magic_link` subject in `supabase/config.toml`, and the sign-in wording in `design/onboarding.md` and the README. Suggested subject: "Your CampuSync code".

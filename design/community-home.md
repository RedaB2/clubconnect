# Community home and the MENASA pilot

Members should have a reason to open the app on a day when there is no event. Home answers “What changed in my community?” The calendar answers “What am I going to?”

## The 13 reference screens

| Screens | Decision | How to try it |
| --- | --- | --- |
| 1 | Home is the selected community’s feed, ordered by publication time. Only owners, admins and eligible e-board members see the publishing menu. | Vote, change your choice, open a board post or RSVP in place. Pull down to refresh. Switch clubs from the top left. |
| 2–3 | Use one Upcoming/Past control in My events. Group a member’s RSVPs separately from events still open to them. | Open My events from Home. Upcoming shows cancellations affecting you first. Past distinguishes attended and ended events. |
| 4 | One identity works across clubs. An RSVP records attendance eligibility for a particular event. | Tap the QR icon on Home, My events or Profile. On a compatible signed-in iPhone, save the same code to Wallet. Organizers verify the event’s RSVP before admitting a member. |
| 5 | About is reachable from the information button beside Updates and from the club page. | Read rules, open a board member’s profile and send a direct message. Organizers can edit rules in Edit club. |
| 6 | Recommendations explain what two members have in common. | Browse Everyone, Students, Alumni or For you. Search by name, major or interest. |
| 7 | Club cards show a cover, identity, member count, active selection and review work. | Search, join, or use the plus button to create a club. Edit the logo, colors and description on its page. |
| 8 | Each joined club has one text conversation. DMs stay private to their participants. | Open Messages, filter by club, send a group message, then check a separate DM. |
| 9–10 | Membership and role labels come from club records. Members see their own clubs and only mutual clubs on another profile. | Browse a suggested profile, then check your own membership list. |
| 11–13 | Profile editing uses a fixed interest vocabulary. No self-entered affiliations, résumé uploads or custom tiers. | Edit interests and save. The directory reranks. Graduation term and year determine student or alumni status. |

## Interaction decisions

- Native tabs keep Home, People, Clubs, Messages and Profile in the same order. iPad can show the system sidebar. The UI uses system materials and Dynamic Type. Larger text moves the calendar filter to a menu and stacks voting controls.
- Members choose up to six of 24 interests. Within the selected club, the strongest two overlaps appear first. For you lists all matches by shared count and then name. A biography, job title or major cannot raise a match score. A profile with no shared interest gets no invented recommendation.
- Members can change a single vote up to the deadline. Organizers choose two to five choices and a duration of one, three or seven days. The feed refreshes at closing and shows aggregate counts. The database checks roles, membership and poll deadlines.
- Existing event records with unknown publication dates sort below dated posts. My events still sorts by the event schedule. A canceled event cannot be checked into.
- Verified USC accounts retain the current join flow. Personal-email alumni still request approval. Creating a club requires an eligible student. Public membership, request-only clubs, invitation QR codes and broader identity providers remain decisions for a future rollout.

## Before distribution

1. Apply all pending SQL migrations in order. The member pass, e-board, inbox and announcements migrations precede polls, chat, club details and structured interests. Use a disposable database to run the rollback scripts under `supabase/tests`.
2. Deploy `member-pass` and configure the Wallet signer as described in the [README](../README.md). Coordinate the cutover from old event passes with organizers. Verify one physical-device add, offline display and a check-in for two separate reservations.
3. Configure [announcement push](../docs/club-announcements.md) and test on signed devices. Verify private Realtime broadcasts with two signed-in members. Chat broadcasts carry a change signal and the app reloads history through the membership-checked API.
4. Test a verified student, a pending alum, an approved alum, a publisher and an organizer against staging. Confirm that another club’s roster, message history and vote controls remain inaccessible to nonmembers.

## First two weeks

Start with MENASA. In week one, ask the board to publish one announcement and a poll. Watch new members find a relevant person, vote, find their pass and join chat. Ask what stopped them, especially at sign-in and approval.

In week two, observe one real check-in and ask returning members what brought them back between events. Compare student and alumni feedback, record any missed notifications, and review privacy concerns with the board. Use those findings to decide which admission models to pilot next and what a second community needs. Keep the name and logo open until the team chooses a direction.

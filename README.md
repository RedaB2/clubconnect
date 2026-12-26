# CampuSync

A native iPhone and iPad app for community updates, events and conversations. MENASA at USC is the first community. Verified USC members can join clubs with open admissions. Personal-email alumni request approval from each club.

[Design decisions and two-week pilot plan](design/community-home.md)

<img src="media/home-iphone.jpg" alt="Community poll and event" width="222"> <img src="media/people-iphone.jpg" alt="Recommendations based on shared interests" width="222"> <img src="media/inbox-iphone.jpg" alt="Club chats and private conversations" width="222">

## Using the pilot

On cold launch, the CSync mark appears above the CampuSync name. The mark grows to fill the screen and reveals the app. First-time visitors can swipe through three examples before signup. They show a club gathering, the member pass used at check-in, and a conversation with an alum. Tap **Get started** on the third page to sign up or sign in. People opening a shared link go directly to that flow, and returning members go straight back to their account.

To try the pilot without an account, finish the introduction and choose **Explore the sample community**.

1. Type your email and tap **Email me a code**. New and returning members use the same field. Students use their @usc.edu address, and alumni can use any address. Before you send, CampuSync says what your address means: a USC address can join a club right away, and any other address comes in as an alum who needs each club’s approval. A club link puts the club’s name on this screen. Type the six digits from the email. The last digit submits the code. It expires after ten minutes. If one is already in your inbox, choose **I already have a code**.
2. Enter a name, graduation term, and year, then choose your first club. A personal-email alum saves a profile before applying to any clubs. Current students with a verified USC address can also create a club. Current students also choose freshman, sophomore, junior, senior, or graduate student. A spring graduate becomes an alum on June 1 and a fall graduate on January 1 of the following year, in Los Angeles time.
3. **Home** shows announcements, polls and events in the selected club. Tap the name at the top left to switch. Select one poll option to see the results, then tap another option to change your vote. Open an announcement for the full post. Tap the information button beside Updates to see **About**, the board, rules and alert settings. Owners, admins and e-board members can post using **+**. Only owners and admins manage events.
4. **My events** on Home has one Upcoming/Past control. RSVP in the feed or open an event for details, Calendar and sharing. One member QR works across events and clubs. Find it on Home, My events, Profile or a current RSVP. A canceled event stops accepting RSVPs and check-ins. Organizers can finish check-in for up to a day after an event ends. The pass remains valid elsewhere.
5. Tap a profile photo or pull down at the top of a profile to expand it. Tap again or scroll up to collapse it. In **Profile → Edit**, choose up to six interests. **People** explains each suggested match in the selected club. **For you** shows all matches, and Students and Alumni filter the directory. Another member’s profile shows only communities you share. **Messages** has one text chat per joined club plus private conversations. Filtering the inbox leaves Home’s club unchanged. In a large club, the list of people you can message loads as you scroll, and search covers everyone in the club.
6. Use **Clubs** to discover or create a community. Organizers can customize the logo, colors, description and rules in **Edit club**. Open a club for the next three events, membership review and role controls. **View as a member** hides organizer tools.
7. In the sample, you enter MENASA as its fictional organizer, Noor Haddad. Open **Clubs → MENASA → View as a member** to see the member experience. Sample events, membership changes, and messages stay on your device. Use **Profile → Leave sample community** to return to sign-in. Verified USC members can also open the sample from Clubs. The guest demo includes an offline, fictional member code for trying RSVP lookup and check-in. Try the poll, RSVP to Coffee at the Majlis, then open Past to see Culture night.

<img src="media/profile-iphone.jpg" alt="A profile with structured interests and joined communities" width="235"> <img src="media/profile-cover-iphone.jpg" alt="The same portrait expanded into a profile cover" width="235"> <img src="media/sample-member-pass.jpg" alt="The reusable QR code for the fictional sample member" width="235">

### Club leadership and admissions

The owner and up to two additional admins can manage events, review membership requests, and open or close admissions in **Edit club**. In **Club leadership**, the owner can also appoint eligible current student members to the e-board. Their club title appears in People and on their profile. E-board members can publish club announcements. Event, membership, and role-management permissions stay separate. Closing admissions stops new applications and joins. Organizers can still review requests already submitted.

Open **Announcements** on a club page to read updates or change that club’s push preference. See the [club announcement guide](docs/club-announcements.md) for iOS permission and APNs deployment details.

The owner can offer the presidency to an eligible student at any time. The recipient opens **Review ownership offer** and accepts or declines. Until acceptance, the current owner keeps the position and can cancel the offer. Acceptance gives the new owner control of appointments and transfers, and the former owner becomes a regular member.

Owners see a handoff reminder at the top of Home, whichever club is selected, during the 90 days before their graduation cutoff. After graduation, the outgoing owner can still arrange the transfer. If a closed club has no eligible successor, the owner can reopen admissions from the leadership screen so a current student can join. Day-to-day administration passes to the remaining student admins until a successor accepts. An owner must complete the handoff for each club before deleting their account. If they are the club’s only member, they can explicitly close it from **Club leadership**.

### Join with a personal email

1. Type your personal email, enter the six-digit code, and create a profile with your name and a past graduation term. You can do this before choosing a club.
2. Find your former club and tap **Request to join**. You can include a short note about when you were involved. You can apply to several clubs at once. If MENASA approves you while another club is deciding, MENASA appears in **My clubs** and the other club stays under **Your requests**. Each organizer only reviews their own club’s applications.
3. The club’s organizer opens **Clubs → their club → Membership requests**, reviews the applicant’s name, verified email, graduation term, and note, then approves or declines. Each approval opens that club’s events, people, and messaging. An applicant can send a new request after a withdrawal or decline. If they applied through a shared event, a pending request remembers that event across app restarts and opens it after approval.
4. To point alumni at a particular club, use **Share alumni signup** on its page. The shared link selects the club. The recipient still needs an organizer’s approval. Installing the internal TestFlight build requires separate access to the beta.

<img src="media/alumni-requests-iphone.jpg" alt="Two alumni applications awaiting independent decisions" width="235"> <img src="media/alumni-clubs-iphone.jpg" alt="One approved club and one pending request in a two-club membership test" width="235"> <img src="media/alumni-review-iphone.jpg" alt="An organizer reviewing a fictional alum's application in the sample community" width="235">

For the comparison of onboarding approaches and the pilot design decision, see [Joining a club](design/onboarding.md). For the screens themselves, see [Signing in](design/sign-in.md). The other forms follow [the same style](design/forms.md).

### Test Apple Wallet on iPhone

1. Sign in on a compatible iPhone and open **Profile → Member pass**. No RSVP is required. Alumni who are waiting for club approval can open their pass from **Account**.
2. Tap **Add to Apple Wallet**, then **Add** in Apple’s sheet. A network connection is required to issue the signed pass. Wallet can display the installed pass offline. The app also saves the pass in the device Keychain each time a signed-in member opens the app with a connection. If the app later starts without one, **Show member pass** opens the saved copy from the connection screen. The button also appears on the opening screen when loading takes more than a few seconds. Signing out, deleting the account or switching accounts removes it.
3. An organizer opens an event and chooses **Manage event → Check in members**. Scan the QR from the app or Wallet, or enter the printed code and choose **Look up member**.
4. Check the member’s name, student or alumni status, and RSVP. Choose **Check in member** to record attendance for that event. A repeat scan shows **Already checked in**. A missing RSVP never creates a registration.

<img src="media/events-iphone.jpg" alt="Upcoming RSVPs and events" width="222"> <img src="media/campus-clubs-iphone.jpg" alt="Club directory" width="222"> <img src="media/club-page-iphone.jpg" alt="Board members and community details" width="222">

## Running and testing

Open the **CampuSync** scheme in `CampuSync.xcodeproj` with Xcode 27.3. The deployment target is iOS 17. Use **Product → Test** with an iPhone or iPad simulator. The project uses Swift Package Manager. To regenerate the Xcode project after editing `project.yml`, use XcodeGen 2.49.0.

The UI suite covers feed voting and posting, a text-only community chat, structured interest changes, shared profiles, e-board appointments and announcements, per-club push preferences, cross-club messaging, reusable member passes, admissions, and event cancellation in the sample community. The account-backed tests also cover an owner’s deletion flow, a transfer between two signed-in members, and returning to a shared event after club approval. Those tests need accounts, and skip without them. To include them, run the tests through `supabase/local/run.sh`, which gives them fictional accounts in a throwaway database on this Mac:

```sh
supabase/local/run.sh xcodebuild test -scheme CampuSync -destination 'platform=iOS Simulator,name=iPhone 17e' \
  -only-testing:CampuSyncUITests/OnboardingTests -only-testing:CampuSyncUITests/OwnershipTransferIntegrationTests \
  -only-testing:CampuSyncUITests/LeadershipTests/testOwnerReviewsAllOwnedClubsBeforeDeletingAccount
```

A simulator Debug build accepts a loopback fixture API via `CAMPUSYNC_LOCAL_API_URL`. The offline pass, recipient list, message delivery and [secondary screen](CampuSyncUITests/SecondaryScreenTests.swift) tests use the same setting with a [small stand-in service](CampuSyncUITests/LoopbackService.swift) that runs inside the test. Debug builds also accept `-CampuSyncLargeSample`, which adds several hundred fictional members to a new sample community, and `-CampuSyncCameraDenied`, which shows the pass scanner as it looks without camera access. [Onboarding fixtures](CampuSyncUITests/OnboardingTests.swift) · [Transfer fixtures](CampuSyncUITests/OwnershipTransferIntegrationTests.swift)

The internal **MENASA Pilot** group is managed in [App Store Connect](https://appstoreconnect.apple.com/apps/6840182659/testflight). The [campus invitation](https://redab2.github.io/clubconnect/?club=menasa) opens the installed app. TestFlight enrollment is separate. The invitation page lives in `docs/` and is served from the `gh-pages` branch.

## Shared service

The app uses Supabase for email authentication, member-scoped PostgreSQL operations, private Realtime signals and Edge Functions for Wallet signing and announcement push. The iOS app uses the public project URL and publishable key. The selected club never grants organizer authority on its own. Each privileged operation checks membership on the server. Wallet signing material stays in Edge Function secrets.

When a direct message is sent or read, Supabase Realtime signals the participants’ open inboxes. A community message signals only the corresponding club channel. Each device retrieves new messages through the authenticated conversation API. The app also catches up after reconnecting. An unsent message stays on the device and keeps its ID, so sending it again can’t post it twice. The app tries again while it’s open, on any screen. If the server refuses a message, for example because the recipient deleted their account, it shows **Not sent** and waits for the sender to retry it or remove it from the outbox. Later messages don’t wait for it.

Verification emails use Resend on the verified `mail.worldniche.app` domain. Each email contains a six-digit code and no link. USC’s mail scanner opens links within seconds of delivery, and Supabase’s link and code share one token, so a link in the email makes the code expire before anyone can use it. On hosted, set the SMTP sender name to **CampuSync** and apply the confirmation and magic-link subjects and template from `supabase/config.toml`. [SMTP settings](https://supabase.com/dashboard/project/kdbuclwxzgndhpukxwrn/auth/smtp) · [Email template](supabase/templates/sign-in.html)

Apply the database migrations before distributing this build. The [rollout note](docs/hosted-rollout.md) lists what hosted already has and what is left. Deploy the `member-pass` function for Wallet issuance and configure [announcement push delivery](docs/club-announcements.md) for device notifications. Retire the deployed `event-pass` function when rolling out this build. Already-installed event passes can remain visible in Wallet, but their codes can no longer admit anyone. Older app versions can still read their clubs and reservations. Their profile editor can keep existing interests but can’t add ones outside the new list. Organizers and members need the new app for QR check-in. The member pass reuses the existing Pass Type ID and team. Configure the base64-encoded PEM materials in the Edge Function secrets `WALLET_WWDR_CERT_B64`, `WALLET_SIGNER_CERT_B64`, and `WALLET_SIGNER_KEY_B64`. Never bundle the signing key in the app. Verify the configured signer on a compatible iPhone before release.

Existing clubs only recorded organizer flags. The ownership migration chooses an existing organizer, preferring a current student and using the lowest member UUID to break ties. It keeps up to two other eligible organizers as admins. A club with no recorded organizer stays unclaimed.

Versioned schema changes live in `supabase/migrations/`. The scripts in `supabase/tests/` run against a migrated database with an administrative PostgreSQL connection. They roll back their synthetic users, clubs, messages, and tickets.

### Blocking, leaving and removing

Someone’s profile ends with **Report profile** and **Block**. After blocking, the two people can’t send each other direct messages, and the person who blocked no longer sees the other in People, chats or the inbox. The other person isn’t told, and can still see the profile of whoever blocked them in clubs they share. Organizers keep seeing people they blocked, marked **Blocked**, so they can still manage the club. **Profile → Blocked people** lists everyone and unblocks them.

A member leaves from the end of the club’s page. The owner has to hand the club over first. Admins can remove members and e-board members from their profile, and only the owner can remove an admin. A student who was removed can’t join again until an organizer chooses **Removed members → Let back in**. Alumni can send a new request instead. Leaving and being removed both delete that person’s RSVPs, votes and messages in the club, including direct messages for both sides. Reports keep their copy.

### RSVPs

The owner and admins see how many people have an RSVP and how many have checked in, in the event list and on the event’s page. The count on the page opens the list of names. Members and the e-board don’t see either.

### Reports and removed posts

Members can report a profile, a direct message they received, or someone else's chat message, poll or announcement. People can delete their own chat messages. The owner, admins and e-board can delete any chat message, poll or announcement in their club. A deleted chat message leaves a note in its place without the original text. Polls and announcements disappear.

Reports are stored in `club_private.content_reports`, which app accounts can't read. Each row has a copy of the reported text, so it stays readable after the post is deleted. A reported profile includes the photo in `photo`. One person can report a post once, and a profile again only after it changes. In the Supabase dashboard, open **Table Editor**, choose the `club_private` schema and open `content_reports`, or run this in the SQL editor:

```sql
select r.reported_at, c.name as club, r.kind, r.content, a.name as author, m.name as reported_by, r.post_id
from club_private.content_reports r
join club_private.clubs c on c.id=r.club_id
left join club_private.members a on a.club_id=r.club_id and a.id=r.author
left join club_private.members m on m.club_id=r.club_id and m.id=r.reporter
order by r.reported_at desc;
```

Nothing sends an alert when a report arrives, so check the table regularly or add a Supabase Database Webhook on it. To take down a reported post yourself, delete its row from `polls` or `announcements`. A reported direct message has kind `direct` and a profile has kind `profile`, with the member’s ID in `post_id`. For a chat message, run `update club_private.community_messages set removed_by='board', body='Removed by the board' where id='…'`.

## Artwork

The sample coffee photo was created with built-in ImageGen and is bundled at [gathering.jpg](CampuSync/Assets.xcassets/Gathering.imageset/gathering.jpg). The welcome photo is an AI-generated campus scene. The five bundled portraits depict fictional members of the sample community and were created with OpenAI image generation. Live members choose their own profile photos. The app icon and launch screen share the CSync mark. CampuSync pairs Bricolage Grotesque SemiBold headings with native interface text. [Bricolage Grotesque](https://github.com/ateliertriay/bricolage) · [Font license](docs/fonts/BricolageGrotesque-OFL.txt)

<details>
<summary>Image generation prompt</summary>

Use case: photorealistic-natural. A 3:2 horizontal editorial photograph for a Middle Eastern and North African student club's campus coffee gathering. Close and tactile, slightly overhead, late afternoon sun falls across a small round patterned tiled table, one hammered brass coffee pot, two ivory demitasse cups, a little dish of dates, edge of a linen sleeve and hand passing a cup. Rust terracotta tile, coffee-brown shadows, warm cream and faded teal details. Analog film grain, candid independent magazine photography, strong geometric shadows. Cut off table edges, no lettering, no words or graphics.

</details>

# CampuSync

<img src="design/csync.svg" alt="CSync" width="144">

A native iPhone and iPad community app for USC students and alumni. MENASA is the pilot club. Students can use a verified USC address across campus clubs. Alumni who have lost their USC address can create an account with a personal email and apply to individual clubs.

<img src="media/welcome-iphone.jpg" alt="Campus, alumni, and returning sign-in on the Release welcome screen" width="235"> <img src="media/campus-clubs-iphone.jpg" alt="Campus club directory in the CampuSync palette" width="235"> <img src="media/club-page-iphone.jpg" alt="MENASA’s club page with upcoming events in its own colors" width="235">

<img src="media/people-iphone.jpg" alt="The MENASA directory in dark mode" width="215"> <img src="media/inbox-iphone.jpg" alt="The account inbox with an unread Campus Cinema conversation above a read MENASA thread" width="215"> <img src="media/conversation-iphone.jpg" alt="A club conversation and its rounded message composer" width="215">

## Using the pilot

On cold launch, the CSync mark appears above the CampuSync name. The mark grows to fill the screen and reveals the app. First-time visitors can swipe through three examples before signup. They show a club gathering, the member pass used at check-in, and a conversation with an alum. Tap **Get started** on the third page to choose how to join or sign in. People opening a shared link go directly to that flow, and returning members go straight back to their account.

[Watch the first-launch experience](media/first-launch.mp4)

1. Choose **USC Email** to use your USC address or **Alum** to use a personal address. A club link can take an alum directly into signup. Open the verification link on the device that started sign-in, or enter the email’s six-digit code in the app. Both expire after ten minutes.
2. Enter a name, graduation term, and year, then choose your first club. A personal-email alum saves a profile before applying to any clubs. Current students with a verified USC address can also create a club. Current students also choose freshman, sophomore, junior, senior, or graduate student. A spring graduate becomes an alum on June 1 and a fall graduate on January 1 of the following year, in Los Angeles time.
3. Use **Clubs** to find, join, or create clubs. Open a club to see its next three events. Tap a date to open the event, or **See all upcoming events** for a longer calendar. The club menu in Events and People switches the active community.
4. The app keeps the same canvas, cards, and text colors as you switch clubs. Your selected club supplies accent colors for links, controls, date tiles, and artwork. Messages and Profile keep that accent when you open them. Organizers can change the logo and both colors in **Edit club**. **View as a member** hides management tools. In **Club leadership**, the owner can appoint up to two additional admins and offer ownership to a current student member with a verified USC address. MENASA’s initial organizer can redeem the private invitation in Profile.
5. Open another member’s profile in People and tap **Message**, or start a conversation in **Messages**. The inbox opens across your clubs. Unread conversations appear first with a club label. Read conversations are grouped by club. Use the inbox filter to focus on one club without changing the club selected elsewhere. Each conversation stays private to its participants and its original club.
6. RSVP to an event and open **View RSVP**. Your reusable code is under **Profile → Member pass** and **Show member pass** on an upcoming RSVP. Signed-in members can add the same code to Apple Wallet on a compatible iPhone. The Calendar editor, share sheet, and manual or camera-assisted check-in use native iOS controls. Organizers can cancel a published event from **Manage event**. A canceled event stops accepting RSVPs and check-ins, and attendees can still see its cancellation in **My events**. Your member pass remains valid for other events.
7. Choose **Explore the sample community** on the welcome screen to try CampuSync without an account. You enter MENASA as its fictional organizer, Noor Haddad. Open **Clubs → MENASA → View as a member** to see the member experience. Sample events, membership changes, and messages stay on your device. Use **Profile → Leave sample community** to return to sign-in. Verified USC members can also open the sample from Clubs. The guest demo includes an offline, fictional member code for trying RSVP lookup and check-in.

<img src="media/profile-iphone.jpg" alt="A centered member profile with class standing and graduation term" width="235"> <img src="media/sample-member-pass.jpg" alt="The reusable QR code for the fictional sample member" width="235">

### Club leadership and admissions

The owner and up to two additional admins can manage events, review membership requests, and open or close admissions in **Edit club**. In **Club leadership**, the owner can also appoint eligible current student members to the e-board. Their club title appears in People and on their profile. E-board members can publish club announcements. Event, membership, and role-management permissions stay separate. Closing admissions stops new applications and joins. Organizers can still review requests already submitted.

Open **Announcements** on a club page to read updates or change that club’s push preference. See the [club announcement guide](docs/club-announcements.md) for iOS permission and APNs deployment details.

The owner can offer the presidency to an eligible student at any time. The recipient opens **Review ownership offer** and accepts or declines. Until acceptance, the current owner keeps the position and can cancel the offer. Acceptance gives the new owner control of appointments and transfers, and the former owner becomes a regular member.

Owners receive a handoff reminder during the 90 days before their graduation cutoff. After graduation, the outgoing owner can still arrange the transfer. If a closed club has no eligible successor, the owner can reopen admissions from the leadership screen so a current student can join. Day-to-day administration passes to the remaining student admins until a successor accepts. An owner must complete the handoff for each club before deleting their account. If they are the club’s only member, they can explicitly close it from **Club leadership**.

### Join with a personal email

1. Choose **Alum**, verify your personal email, and create a profile with your name and a past graduation term. You can do this before choosing a club.
2. Find your former club and tap **Request to join**. You can include a short note about when you were involved. You can apply to several clubs at once. If MENASA approves you while another club is deciding, MENASA appears in **My clubs** and the other club stays under **Your requests**. Each organizer only reviews their own club’s applications.
3. The club’s organizer opens **Clubs → their club → Membership requests**, reviews the applicant’s name, verified email, graduation term, and note, then approves or declines. Each approval opens that club’s events, people, and messaging. An applicant can send a new request after a withdrawal or decline. If they applied through a shared event, a pending request remembers that event across app restarts and opens it after approval.
4. To point alumni at a particular club, use **Share alumni signup** on its page. The shared link selects the club. The recipient still needs an organizer’s approval. Installing the internal TestFlight build requires separate access to the beta.

<img src="media/alumni-requests-iphone.jpg" alt="Two alumni applications awaiting independent decisions" width="235"> <img src="media/alumni-clubs-iphone.jpg" alt="One approved club and one pending request in a two-club membership test" width="235"> <img src="media/alumni-review-iphone.jpg" alt="An organizer reviewing a fictional alum's application in the sample community" width="235">

For the comparison of onboarding approaches and the pilot design decision, see [Joining a club](design/onboarding.md).

### Test Apple Wallet on iPhone

1. Sign in on a compatible iPhone and open **Profile → Member pass**. No RSVP is required. Alumni who are waiting for club approval can open their pass from **Account**.
2. Tap **Add to Apple Wallet**, then **Add** in Apple’s sheet. A network connection is required to issue the signed pass. Wallet can display the installed pass offline.
3. An organizer opens an event and chooses **Manage event → Check in members**. Scan the QR from the app or Wallet, or enter the printed code and choose **Look up member**.
4. Check the member’s name, student or alumni status, and RSVP. Choose **Check in member** to record attendance for that event. A repeat scan shows **Already checked in**. A missing RSVP never creates a registration.

<img src="media/events-iphone.jpg" alt="The Events tab on iPhone" width="235"> <img src="media/events-ipad.jpg" alt="Events in an adaptive split view on iPad" width="395">

## Running and testing

Open the **CampuSync** scheme in `CampuSync.xcodeproj` with Xcode 27.2. The deployment target is iOS 17. Use **Product → Test** with an iPhone or iPad simulator. The project uses Swift Package Manager. To regenerate the Xcode project after editing `project.yml`, use XcodeGen 2.49.0.

The UI suite covers e-board appointments and announcements, per-club push preferences, cross-club messaging, reusable member passes, admissions, and event cancellation in the sample community. The account-backed tests also cover an owner’s deletion flow, a transfer between two signed-in members, and returning to a shared event after club approval. Those tests require disposable fixtures. A simulator Debug build accepts a loopback fixture API via `CAMPUSYNC_LOCAL_API_URL`. [Onboarding fixtures](CampuSyncUITests/OnboardingTests.swift) · [Transfer fixtures](CampuSyncUITests/OwnershipTransferIntegrationTests.swift)

The internal **MENASA Pilot** group is managed in [App Store Connect](https://appstoreconnect.apple.com/apps/6840182659/testflight). The [campus invitation](https://redab2.github.io/clubconnect/?club=menasa) opens the installed app. TestFlight enrollment is separate. The invitation page lives in `docs/` and is served from the `gh-pages` branch.

## Shared service

The hosted Supabase project runs email authentication, member-scoped PostgreSQL operations, direct messages, and an Edge Function for Wallet signing. The iOS app uses the public project URL and publishable key. The selected club never grants organizer authority on its own. Each privileged operation checks membership on the server. Wallet signing material stays in Edge Function secrets.

When a message is sent or read, Supabase Realtime signals the participants’ open inboxes. Each device retrieves new messages through the authenticated conversation API. The app also catches up after reconnecting.

Verification emails use Resend on the verified `mail.worldniche.app` domain. The app requests the pilot’s registered email callback so members can sign in throughout the rollout. For the CampuSync release, set the hosted SMTP sender name to **CampuSync**, apply the confirmation and magic-link subjects and template from `supabase/config.toml`, and allow both callback URLs listed there. The email includes a same-device sign-in link and a six-digit code. [SMTP settings](https://supabase.com/dashboard/project/kdbuclwxzgndhpukxwrn/auth/smtp) · [Email template](supabase/templates/sign-in.html)

Apply the database migrations before distributing this build. Deploy the `member-pass` function for Wallet issuance and configure [announcement push delivery](docs/club-announcements.md) for device notifications. Retire the deployed `event-pass` function when rolling out this build. Already-installed event passes can remain visible in Wallet, but their codes can no longer admit anyone. Older app versions can still read their clubs and reservations. Organizers and members need the new app for QR check-in. The member pass reuses the existing Pass Type ID and team. Configure the base64-encoded PEM materials in the Edge Function secrets `WALLET_WWDR_CERT_B64`, `WALLET_SIGNER_CERT_B64`, and `WALLET_SIGNER_KEY_B64`. Never bundle the signing key in the app. Verify the configured signer on a compatible iPhone before release.

Existing clubs only recorded organizer flags. The ownership migration chooses an existing organizer, preferring a current student and using the lowest member UUID to break ties. It keeps up to two other eligible organizers as admins. A club with no recorded organizer stays unclaimed.

Versioned schema changes live in `supabase/migrations/`. The scripts in `supabase/tests/` run against a migrated database with an administrative PostgreSQL connection. They roll back their synthetic users, clubs, messages, and tickets.

## Artwork

The sample coffee photo was created with built-in ImageGen and is bundled at [gathering.jpg](CampuSync/Assets.xcassets/Gathering.imageset/gathering.jpg). The welcome photo is an AI-generated campus scene. The five bundled portraits depict fictional members of the sample community and were created with OpenAI image generation. Live members choose their own profile photos. The app icon and launch screen share the CSync mark. CampuSync pairs Bricolage Grotesque SemiBold headings with native interface text. [Bricolage Grotesque](https://github.com/ateliertriay/bricolage) · [Font license](docs/fonts/BricolageGrotesque-OFL.txt)

<details>
<summary>Image generation prompt</summary>

Use case: photorealistic-natural. A 3:2 horizontal editorial photograph for a Middle Eastern and North African student club's campus coffee gathering. Close and tactile, slightly overhead, late afternoon sun falls across a small round patterned tiled table, one hammered brass coffee pot, two ivory demitasse cups, a little dish of dates, edge of a linen sleeve and hand passing a cup. Rust terracotta tile, coffee-brown shadows, warm cream and faded teal details. Analog film grain, candid independent magazine photography, strong geometric shadows. Cut off table edges, no lettering, no words or graphics.

</details>

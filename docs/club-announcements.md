# Club announcements

Open **Clubs**, choose a joined club, then open **Announcements**. Current owners, admins and eligible e-board members can use the compose button to post a title and message. They can also delete any announcement, which cancels alerts that haven't been sent yet. Ordinary members can read and report posts. The board shows the 100 most recent posts.

**Push alerts for this club** is an account preference for the selected membership. It defaults to on. No device alerts are requested until the member chooses **Enable app notifications** or has already granted iOS permission. iOS Settings controls the app-wide permission. Members can mute one club on all their devices and still read its posts. The sample community saves posts and preferences locally and never registers devices for sample accounts.

## Deploying remote push

1. Apply the database migrations. They create the membership-checked RPCs, device registrations and pending-delivery queue. Announcements can be posted and read as soon as the migrations are applied.
2. Enable **Push Notifications** for the app identifier in Apple Developer and refresh the provisioning profile. The target includes an `aps-environment` entitlement. Debug builds use development APNs and Release builds use production. If using a custom signing configuration, set `PUSH_ENVIRONMENT` to match its signed entitlement.
3. Create an APNs token signing key in Apple Developer with access to this bundle and the environments being tested. Configure the following Supabase Edge Function secrets in the deployment environment. Never include the key or worker secret in the iOS target or source control.

   | Secret | Value |
   | --- | --- |
   | `APNS_TEAM_ID` | Apple Developer team ID |
   | `APNS_KEY_ID` | APNs signing key ID |
   | `APNS_PRIVATE_KEY` | PEM contents of the APNs `.p8` key |
   | `APNS_TOPIC` | Bundle identifier, currently `com.redaboutayeb.clubconnect` |
   | `ANNOUNCEMENT_WORKER_SECRET` | Random secret, for example the output of `openssl rand -hex 32` |

   The worker uses the built-in `SUPABASE_URL` and the default key in `SUPABASE_SECRET_KEYS`, with a fallback to the legacy `SUPABASE_SERVICE_ROLE_KEY`. Keep these server-side.
4. Deploy the `announcement-push` Edge Function. The checked-in config disables gateway JWT validation for this function because the worker checks its own bearer credential. An ordinary app token does not authorize delivery.
5. Enable Supabase Cron and `pg_net`, and store the project URL as `announcement_project_url` and the same worker secret as `announcement_worker_secret` in Supabase Vault. Install the following job once in the target project's SQL editor.

   ```sql
   select cron.schedule('send-club-announcements', '* * * * *', $job$
     select net.http_post(
       url := (select decrypted_secret from vault.decrypted_secrets where name='announcement_project_url')
              || '/functions/v1/announcement-push',
       headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer ' ||
              (select decrypted_secret from vault.decrypted_secrets where name='announcement_worker_secret')),
       body := '{}'::jsonb, timeout_milliseconds := 110000
     );
   $job$);
   ```

Each run sends batches of ten for up to 50 seconds, claiming each batch just before it is sent. Every claim checks current membership, an active account session, a registered device and the club preference. Temporary errors retry with backoff. Invalid device tokens are removed. Jobs expire after 24 hours or ten attempts. Look for non-2xx invocations in Edge Function logs and check queue depth and age if announcements appear in the app without alerts. For larger clubs, increase worker frequency or run multiple workers. Claims are leased independently.

For a device smoke test, sign in on a provisioned iPhone, enable app notifications, and have a publisher post in two joined clubs. Mute one club and confirm the next post appears only in its board. A push from the unmuted club should open that club's board. Validate both sandbox and TestFlight production delivery before release. See [Supabase scheduled Edge Functions](https://supabase.com/docs/guides/functions/schedule-functions) and [Apple's APNs request documentation](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns).

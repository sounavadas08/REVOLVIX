# Configure REVOLVIX online accounts

REVOLVIX supports email and password accounts, email link or code confirmation, password recovery, and sign-out. An account syncs liked tracks and paused positions across linked Windows and Android devices. The app keeps audio files on each device. A remote resume suggestion can play once it finds the same imported file by SHA-256.

## Staging project

1. Create a Supabase project and apply the SQL migrations in [supabase/migrations](../supabase/migrations/) in filename order.
2. Enable email sign-in, new user sign-up and email confirmation.
3. Under **Authentication → URL Configuration → Redirect URLs**, add `revolvix://auth-callback` and `http://127.0.0.1:*/auth-callback` so confirmation and password-reset links return directly to REVOLVIX on Android and Windows.
   - Even without custom redirect URLs, clicking the confirmation link verifies the address on Supabase (you can ignore a `localhost:3000` browser page and sign in inside REVOLVIX), and you can paste a redirect URL or `?code=` value into the app's **Confirm email** / **Reset password** field.
   - If you configure custom SMTP and want numeric code emails instead of links, set the **Confirm signup** and **Reset password** templates to show `{{ .Token }}`:

   ```html
   <p>Your REVOLVIX code is <strong>{{ .Token }}</strong>.</p>
   <p>Enter this code in REVOLVIX. You can ignore this email if you did not request it.</p>
   ```

4. For staging without custom SMTP, use a project-team email address. The built-in mail service restricts recipients and has a shared rate limit. Configure custom SMTP before opening signup to other addresses. [Supabase email templates](https://supabase.com/docs/guides/auth/auth-email-templates) · [SMTP for authentication](https://supabase.com/docs/guides/auth/auth-smtp)
5. Copy the project HTTPS URL and its `sb_publishable_` key. This key and URL are distributable. Service-role and secret keys belong on trusted backend systems. [Supabase API keys](https://supabase.com/docs/guides/getting-started/api-keys)

## Windows and Android builds

Assign the public project settings in your PowerShell session and run the build for the target platform.

```powershell
$revolvixUrl = "https://YOUR-PROJECT.supabase.co"
$revolvixKey = "sb_publishable_REPLACE_WITH_YOUR_KEY"
flutter run -d windows "--dart-define=SUPABASE_URL=$revolvixUrl" "--dart-define=SUPABASE_PUBLISHABLE_KEY=$revolvixKey"
flutter build apk --debug "--dart-define=SUPABASE_URL=$revolvixUrl" "--dart-define=SUPABASE_PUBLISHABLE_KEY=$revolvixKey"
```

Use the same two defines for `flutter build windows --release` and `flutter build appbundle --release`. Open **Settings → REVOLVIX account** in an online build. Builds without those settings continue to use the local library.

## Verify the setup

1. Create an account, complete the email confirmation, sign out and sign back in. Verify that restarting the app restores the session. Request a recovery code and reset the password.
2. Sign into the same account on Windows and Android. Like a track on one device and press **Sync now** on the other. Confirm that removing the like syncs as well.
3. Import the same audio file on both devices. Play and pause it in REVOLVIX on the first device. Open Home on the second to use the resume suggestion.
4. Disable connectivity, make a change, restart the app and reconnect. Check that the queued edit syncs. Make competing edits from both devices to check that a stale edit cannot overwrite a newer server change.
5. Unlink the second device from **Connected devices**. Confirm that the unlinked device loses sync access and that both devices can still open locally stored audio.

The local verification suite covers the SQL API and Dart sync queue with isolated storage. Running the steps above against an actual Supabase project is the remaining hosted acceptance check.

## December 20 account and history fixes

Use `scripts/build-development.ps1 android` or `scripts/build-development.ps1 windows` to include both account settings from the untracked `.env`; the helper refuses missing configuration. Android uses a debug build; Windows uses a release build.

Apply migrations in filename order after checking the hosted migration list. The December 15 listening-history migration must be present before `202612200002_jiosaavn_history.sql`. `202612200001_avatars.sql` creates the public avatar bucket, restricts writes to the signed-in owner's folder, and limits images to 5 MB. The JioSaavn migration extends checkpoint validation without removing account isolation. No admin credential belongs in an app build.

Verify email confirmation and password recovery redirect settings, then sign into the same account on Android and Windows. Play a JioSaavn track, pause it, and verify that the other device retrieves its checkpoint. Upload and replace an avatar from the account page. The three hosted migrations were deployed on December 20 and a rollback-only database check passed cross-device retrieval/account isolation. Actual email delivery and signed-in app interaction remain to verify.

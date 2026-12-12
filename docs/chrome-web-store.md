# Chrome Web Store

How the extension gets into the Chrome Web Store, and how every release reaches it after that. For the maintainer.

**On this page:** [How it works](#how-it-works) · [One time setup](#one-time-setup) · [Each release](#each-release) · [Listing](#listing) · [Privacy tab](#privacy-tab) · [Test instructions](#test-instructions) · [Troubleshooting](#troubleshooting) · [After the first approval](#after-the-first-approval)

## How it works

### Two copies, two ids

| Copy | Its id | Where the id comes from |
| --- | --- | --- |
| Unpacked: inside the app, in each release's `chrome-extension.zip`, and any copy you build | `mlpepodlbdlfobmbcnfmamochhhnohgg` | The `key` in `apps/extension/public/manifest.json` |
| Chrome Web Store | Chosen by the Store when the item is made | The Store item |

The Store refuses a new item whose manifest has a `key`, and nobody holds the private key behind the unpacked id, so the Store copy gets an id of its own. Both copies can sit in one Chrome profile: Chrome treats them as two extensions, with their own settings. Only the first one keeps the shortcut Control Shift C, since Chrome gives a shortcut to one extension at a time. Remove the unpacked copy in `chrome://extensions` before adding the Store copy, or set the Store copy's shortcut in `chrome://extensions/shortcuts`.

The Mac app lets in both ids. Each one is written in two places, and `npm run check -- root` fails while they disagree (`scripts/extension-ids.mjs`):

| Id | TypeScript | Swift |
| --- | --- | --- |
| Unpacked | `EXTENSION_ID` in `packages/core/src/messages.ts` | `unpackedExtensionID` in `apps/mac/Sources/CreativeVaultCore/NativeMessaging/HostManifest.swift` |
| Chrome Web Store | `STORE_EXTENSION_ID` (`null` until the item exists) | `storeExtensionID` (`nil` until the item exists) |

The app writes both ids into Chrome's host manifest every time it opens. An app older than the one that knows the Store id refuses the Store copy: the popup says Chrome can't reach CreativeVault, and the notice after a save adds to update CreativeVault.

### The Store zip

`npm run store-zip` in `apps/extension`, after `npm run build`, writes `store/CreativeVault-<version>-chrome-web-store.zip`: the built `dist` folder, with `manifest.json` at the root and without the `key`. It reads the zip back before it keeps it (`apps/extension/scripts/store-zip.mjs`).

### What a release does

1. A pushed `vX.Y.Z` tag runs the Release workflow (`.github/workflows/release.yml`). It builds the app and the extension, and the Store zip of the same build.
2. It publishes the GitHub release first. So the app that knows the Store id is out before the Store sees the new version.
3. Its last job calls the Chrome Web Store workflow (`.github/workflows/chrome-web-store.yml`). That job uploads the zip to the Store item through the Chrome Web Store API (version 2) and submits it for review. It runs only once the repository variable `CWS_ITEM_ID` is set, and sends only a release whose app lets in that id (`STORE_EXTENSION_ID`): an earlier release is skipped with a warning, and a different id fails the job.
4. Google reviews it, usually in a few days, sometimes a few weeks. Then the Store publishes it, and Chrome updates everyone's copy within hours.

The workflow runs in the `chrome-web-store` environment and runs no code from the repository. It signs in with a Google access token that lasts an hour at most. The token is made from GitHub's own identity for the run (Workload Identity Federation), so no password or key is stored. An OAuth refresh token kept as an environment secret works too.

## One time setup

Steps 1, 2 and 4 happen in the Chrome Web Store developer dashboard, with the Google account that will own CreativeVault there. Only you can do them: they take a payment, a legal declaration and your sign in.

### 1. Make a developer account

1. Turn on [2 Step Verification](https://myaccount.google.com/security) for that Google account. The Store asks for it before anything is published.
2. Open the [developer dashboard](https://chrome.google.com/webstore/devconsole), accept the developer agreement and pay the one time fee of 5 US dollars. The account's email cannot change later.
3. On the **Account** page: set the publisher name (it shows as "Offered by" on the listing), add a contact email and verify it, and tick the emails for published and staged items. Rejection emails always come.
4. Declare whether you publish as a **trader** or a **non trader**. That is your legal call, and Google will not make it for you. A trader's legal name, phone number and address show on the listing.

### 2. Make the item, as a draft

1. Build the zip on your Mac:

   ```bash
   cd apps/extension && npm ci && npm run build && npm run store-zip
   ```

2. In the dashboard, click **Add new item** and upload `apps/extension/store/CreativeVault-<version>-chrome-web-store.zip`.
3. **Do not submit it.** The released app does not know this item's id yet, so a Store copy could not reach it. It stays a draft until the next release submits a newer version.
4. Write down two ids:
   - the **item id**, 32 letters from a to p, on the item's page and in its address;
   - the **publisher id**, in the dashboard's publisher **Settings**.

### 3. Put the Store id in the code

In one pull request, set the item id in both places and check that they agree:

```ts
// packages/core/src/messages.ts
export const STORE_EXTENSION_ID: string | null = 'the item id';
```

```swift
// apps/mac/Sources/CreativeVaultCore/NativeMessaging/HostManifest.swift
public static let storeExtensionID: String? = "the item id"
```

```bash
npm run check -- root core extension mac
```

Merge it into `main`. The next release ships it.

### 4. Fill in the dashboard

Fill in every tab of the item before the first release, since the workflow can only submit an item whose tabs are complete. The text to paste is below: [Listing](#listing), [Privacy tab](#privacy-tab) and [Test instructions](#test-instructions).

On the **Distribution** tab, leave the visibility at **Public**, which lists it in search. The API publishes with the visibility the item already has, and Google says it refuses to publish after a visibility change until one version was published by hand with it. **Unlisted** (out of search, installable from its link) is a quiet way to try the first version, but then the first release's Store step may fail at the submit: submit the version it uploaded once from the dashboard, and later releases go through the API ([Troubleshooting](#troubleshooting)).

### 5. Prepare GitHub

In the repository's **Settings**:

1. **Environments**, **New environment**, named `chrome-web-store`. Under **Deployment branches and tags**, choose **Selected branches and tags** and add the branch `main` and the tag pattern `v*`. A required reviewer is optional: with one, each upload waits for a click in the Actions tab.
2. **Secrets and variables**, **Actions**, **Variables**, as **repository** variables (the Release workflow reads `CWS_ITEM_ID` before the environment applies):

   | Variable | Value |
   | --- | --- |
   | `CWS_PUBLISHER_ID` | The publisher id |
   | `CWS_ITEM_ID` | The item id |
   | `CWS_PUBLISH_TYPE` | Optional. `STAGED_PUBLISH` keeps an approved version waiting until you publish it. Unset, it publishes as soon as it is approved |

### 6. Let the workflow sign in

Choose one way. Workload Identity Federation stores no secret anywhere, so prefer it.

#### Workload Identity Federation (recommended)

Google Cloud trusts GitHub's identity token for runs of this repository in the `chrome-web-store` environment, and lends them a service account. The service account has no rights in Google Cloud: it can act only on the Store items of the publisher that adds it.

1. In the [Google Cloud console](https://console.cloud.google.com), make a project (or pick one) with the same Google account, then open Cloud Shell or install `gcloud` on your Mac.
2. Run this, with your project id in place of `your-project-id`. `1476008069` is this repository's id (`gh api repos/tonybortone/creativevault --jq .id` prints it):

   ```bash
   PROJECT_ID=your-project-id
   REPO_ID=1476008069
   gcloud config set project "$PROJECT_ID"
   gcloud services enable chromewebstore.googleapis.com iam.googleapis.com iamcredentials.googleapis.com sts.googleapis.com
   gcloud iam service-accounts create creativevault-store --display-name="CreativeVault Chrome Web Store"
   gcloud iam workload-identity-pools create github --location=global --display-name="GitHub Actions"
   gcloud iam workload-identity-pools providers create-oidc creativevault --location=global --workload-identity-pool=github \
     --issuer-uri="https://token.actions.githubusercontent.com" \
     --attribute-mapping="google.subject=assertion.sub,attribute.repository_id=assertion.repository_id,attribute.environment=assertion.environment" \
     --attribute-condition="assertion.repository_id == '$REPO_ID' && assertion.environment == 'chrome-web-store'"
   PROJECT_NUMBER="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"
   gcloud iam service-accounts add-iam-policy-binding "creativevault-store@$PROJECT_ID.iam.gserviceaccount.com" \
     --role=roles/iam.workloadIdentityUser \
     --member="principalSet://iam.googleapis.com/projects/$PROJECT_NUMBER/locations/global/workloadIdentityPools/github/attribute.repository_id/$REPO_ID"
   echo "CWS_WORKLOAD_IDENTITY_PROVIDER=projects/$PROJECT_NUMBER/locations/global/workloadIdentityPools/github/providers/creativevault"
   echo "CWS_SERVICE_ACCOUNT=creativevault-store@$PROJECT_ID.iam.gserviceaccount.com"
   ```

3. Add the two values the last lines print as repository variables, `CWS_WORKLOAD_IDENTITY_PROVIDER` and `CWS_SERVICE_ACCOUNT`. Neither is a secret.
4. In the developer dashboard's **Account** page, add the service account's email. A publisher takes one service account. Until it is there, the Store answers 403.

The Chrome Web Store documents service accounts, but not this way of reaching one from GitHub. Others use it, and step 7 proves it works before any release depends on it. If it fails, use the refresh token below.

#### OAuth refresh token

A long lived token with full rights over the publisher's items, so keep it only in the environment.

1. In the same Cloud project: enable the **Chrome Web Store API**. Under **Google Auth Platform**: on **Branding**, name the app and give your email; on **Audience**, choose **External**, then **Publish app**, so its status is **In production**. In **Testing**, the token stops working after 7 days.
2. On **Clients**, create a client of type **Web application** with the redirect address `https://developers.google.com/oauthplayground`. Copy its client id and secret.
3. Open the [OAuth Playground](https://developers.google.com/oauthplayground). Under the gear, tick **Use your own OAuth credentials** and paste them. In step 1 type the scope `https://www.googleapis.com/auth/chromewebstore`, click **Authorize APIs** and sign in with the publisher's Google account. Google warns the app is not verified: continue. In step 2, click **Exchange authorization code for tokens** and copy the refresh token.
4. In the `chrome-web-store` environment, add three **environment secrets**: `CWS_CLIENT_ID`, `CWS_CLIENT_SECRET` and `CWS_REFRESH_TOKEN`.

The token also stops working after 6 months without use, or when you remove the app's access to your account. Then repeat step 3.

### 7. Check the setup

In the **Actions** tab, open **Chrome Web Store**, click **Run workflow** on `main` with the action `status`. The run's summary should say:

```text
Published: none
Submitted: none
```

That proves the sign in and both ids. Nothing is sent.

### 8. Release

Make the next release as usual ([README, Release a new version](../README.md#release-a-new-version)). Its version must be higher than the draft's. Its last job submits the version to the Store. Follow the review on the item's **Status** tab.

## Each release

Nothing more to do: every release that the Release workflow publishes also goes to the Store.

- **Running the Store step again** is safe. It sends nothing when the Store already has that version (in review, staged or published), or a newer one. A version the Store rejected, or whose review was cancelled, is sent again.
- **To run it again**, open the Release run in the Actions tab and re-run its Store job: **Re-run failed jobs**, or, when it passed, that job alone. That reuses the zip of that run, kept 14 days, and leaves the GitHub release as it is. A new run of the Release workflow for the tag (**Run workflow**) also works, but it builds again and replaces the release's files and checksums.
- **One review at a time.** While a version is in review, or approved and staged, the Store takes no new one. The next release's Store step then fails and says so. Wait for the review, or cancel it in the dashboard (at most 6 times a day). A staged version: publish it (`publish-staged`), or choose **Cancel publish** in the dashboard. Then run the Store step again.
- **Staged publishing.** With `CWS_PUBLISH_TYPE` set to `STAGED_PUBLISH`, an approved version waits up to 30 days. Publish it from the dashboard, or run **Chrome Web Store** with the action `publish-staged`. After 30 days it goes back to draft.
- **New permissions** in an update make Chrome ask everyone again, and the extension stays off until they accept. Add one only when a feature needs it, and write its reason in the [Privacy tab](#privacy-tab).
- **The summary** (manifest `description`) and the name come from the zip, so change them in `public/manifest.json`. The unit tests keep them within the Store's limits: 75 characters for the name and 132 for the summary.
- **To roll back**, use the dashboard's rollback: no review, and it is live in about a minute. It publishes the older package again under a new version number that you type, and drops any version in review or staged. The next release must be higher than that number, since the Store step skips a version the Store already has. Type a four part number, such as 0.1.3.1 after 0.1.3, so that 0.1.4 stays free for the fix.

## Listing

On the **Store listing** tab.

| Field | Value |
| --- | --- |
| Description | The text below |
| Category | Art & Design |
| Language | English |
| Store icon | `apps/extension/public/icons/icon-128.png` (already drawn to the Store's size and margins) |
| Screenshots | 1 to 5 images of 1280 by 800 pixels |
| Small promo tile | 440 by 280 pixels. Optional, but the Store favours listings that have one |
| Homepage URL | `https://github.com/tonybortone/creativevault` |
| Support URL | `https://github.com/tonybortone/creativevault/issues` |

No names of other brands, no keyword lists, and no claims of being the best: the Store rejects those.

Description:

```text
CreativeVault saves any part of any website into a library on your Mac, with the code behind it.

Press Control Shift C, or click CreativeVault in the toolbar and choose Start capturing. A capture bar opens. Choose what to keep:

• Section: any part of the page, with its cleaned HTML, the CSS that styles it, its fonts and colours, and a screenshot
• Area: a rectangle you drag, saved like a section
• Motion: the timing of CSS transitions and animations, or a video of an area, up to 30 seconds, with no sound
• Image: the original picture file. An SVG keeps its code
• Fonts and colours: every font on the page with its weights, and up to 12 colours
• Whole page: one tall screenshot, with its HTML and CSS
• Link: the address, the title and the sharing picture

To save text, select it and press the same shortcut, or right click and choose Save selection to CreativeVault.

Your saves go into spaces in the free CreativeVault app for Mac, where you find them again, sort them, and copy them for AI tools.

Needs the CreativeVault app for Mac. Download it free from https://github.com/tonybortone/creativevault/releases and open it once.

Private by design. No account, no server, no analytics. Before it reads any page, the extension asks for your consent and says what it keeps. It reads a page only after you start capturing on it, and hands each save to the app on your Mac. Nothing is sent anywhere else.

Free and open source under the GNU GPL: https://github.com/tonybortone/creativevault
```

## Privacy tab

On the **Privacy** tab. What it says must match [`PRIVACY.md`](../PRIVACY.md) and what the code does, or the Store can take down every item of the publisher.

**Single purpose**

```text
Save the parts of a web page the user picks (sections, areas, images, fonts and colours, motion, whole pages and links) into the user's own CreativeVault library on their Mac, through the companion CreativeVault app.
```

**Permission justifications**

| Permission | Justification |
| --- | --- |
| `activeTab` | Gives access only to the tab the user acts on, after they click the toolbar button, press the shortcut or choose Save selection to CreativeVault. The extension has no host permissions and no content scripts on other pages. |
| `scripting` | Injects the extension's own packaged capture script into that tab, after the same user action, so the user can pick what to save. If a Motion recording stops because that tab reloaded or opened another page, it injects the same script into the next page of that tab, only to say that nothing was kept. No remote code is ever injected. |
| `storage` | Keeps a few settings locally: whether the user agreed to the consent screen, whether the first run is done, the space saved to last and how many times picking was started. During a Motion recording, session storage keeps which tab is recording. Before the user agrees, session storage keeps which tab the shortcut or the right click menu was used on and what it asked for, never page text, until the consent screen is answered or shown again, and at the latest until Chrome closes. |
| `nativeMessaging` | Hands each save to the CreativeVault app on the same Mac (host com.designcheer.creativevault), which writes it into the user's library folder. That is the only place saves go. |
| `contextMenus` | Adds one item, Save selection to CreativeVault, shown only when text is selected. |
| `debugger` | Used only when the user saves a part of a page taller than the window, on that tab. The extension attaches, keeps the page at the size the user saw (Emulation.setDeviceMetricsOverride), takes one screenshot of the chosen part (Page.captureScreenshot), then restores the size and detaches at once, also after an error, and within 30 seconds at most. Before attaching, it calls chrome.debugger.getTargets only to see whether DevTools is already attached to that tab (then it does not attach), and keeps nothing from that list. tabs.captureVisibleTab only captures what is on screen, so it cannot draw a part taller than the window. Nothing is read from the page through the debugger. |
| `tabCapture` | Used only when the user records Motion: after they start capturing on a tab and drag an area, the extension records that tab's picture, cropped to the area, for at most 30 seconds, with no sound, while a red frame shows. |
| `offscreen` | Hosts the recorder for Motion (reason USER_MEDIA), since a service worker cannot record video. It closes when the recording ends. |

**Remote code:** No, I am not using remote code.

**Data usage:** tick what a save keeps, even though it stays on the Mac:

- **Website content**: the parts of pages the user saves (text, HTML, CSS, pictures, fonts and screenshots).
- **Web history**: each save keeps the address and title of the page it came from.

Tick all three certifications: no selling or transfer of user data outside the approved uses, no use or transfer unrelated to the single purpose, and none to decide creditworthiness or for lending.

**Privacy policy URL:** `https://github.com/tonybortone/creativevault/blob/main/PRIVACY.md`

## Consent screen

The Store asks for a prominent disclosure inside the extension, and the user's affirmative consent, before any user data is read, also when it stays on the device ([Disclosure Requirements](https://developer.chrome.com/docs/webstore/program-policies/disclosure-requirements)). A disclosure only in the listing or the privacy policy does not count.

- Until the user chooses Agree, the popup shows the consent screen in place of everything else: what the extension reads and keeps, that pictures, fonts and styles are downloaded again from the site or its image and font hosts, without cookies, that everything goes to the app on this Mac, a link to the privacy policy, then Not now and Agree. Nothing is focused as it opens, so a stray Return agrees to nothing.
- Before Agree, nothing reads a page. The background refuses to inject the content script (`run` in `apps/extension/src/background/index.ts`) and to pass on a save. The popup asks only which window it is in (no tabs come with that answer), nothing about the page or the app.
- The shortcut and the right click menu show the same screen: in the popup, or as `popup/index.html?consent` in a tab of its own when Chrome will not open the popup (before Chrome 127, or with no focused window). The background keeps the tab and the kind of action, never text from the page, in session storage. The next popup takes it, and after Agree there what they asked for goes on within five minutes, only while that tab is still the one in front of the popup's window. A later popup, a popup in another window, or a tab that is no longer in front does not run it; Agree there goes on as in any popup (on the first run, with the app ready, picking starts on the tab in front of that window). When the screen opens as a page in a tab, the background drops it at once, and after Agree that page only says how to start. A selection in a frame, which the page cannot read, is chosen again after Agree.
- Not now reads nothing, and the screen comes back the next time.
- When Chrome still runs the background of another build (a copy loaded from a folder that the app refreshed), the popup offers Finish update first, and the shortcut and the menu read nothing and say so on the page.
- The words are `consentView` in `apps/extension/src/popup/view.ts` and follow [`PRIVACY.md`](../PRIVACY.md). When what the extension reads or keeps changes, change both, and raise `CONSENT_VERSION` in `apps/extension/src/shared/storage.ts` so everyone is asked again.

## Test instructions

On the **Test instructions** tab. Reviewers need the Mac app, or the extension can only say the app is missing.

```text
CreativeVault saves into its companion app for macOS, so please test on a Mac.

1. Download CreativeVault-<version>-mac.zip from https://github.com/tonybortone/creativevault/releases/latest, unzip it and move CreativeVault to Applications.
2. Open it. The app is free and signed ad hoc, not notarized. If macOS blocks it: System Settings, Privacy & Security, Open Anyway.
3. In the app's setup, choose a folder for the library. At the Chrome step, click Skip for now: the extension from the Chrome Web Store is already installed.
4. In Chrome, open any website and click CreativeVault in the toolbar. The first time, a consent screen says what the extension reads and keeps. Choose Agree, and the capture bar opens on the page. Later, click CreativeVault and choose Start capturing, or press Control Shift C. Choose Section in the capture bar, click a part of the page and save it. The save appears in the app.
5. Long screenshot (debugger): save a section taller than the window.
6. Motion (tabCapture, offscreen): choose Motion in the capture bar, drag an area and record.

Without the app, the popup says the app was not found and explains how to install it.
```

## Troubleshooting

What a run of the Chrome Web Store workflow can say.

| The run says | Why | What to do |
| --- | --- | --- |
| The Store step was skipped | `CWS_ITEM_ID` is not a repository variable | Add it under repository variables, not only in the environment |
| Set the repository variables CWS_PUBLISHER_ID and CWS_ITEM_ID | One of them is missing | [Step 5](#5-prepare-github) |
| No way to sign in | Neither sign in is set up | [Step 6](#6-let-the-workflow-sign-in) |
| Branch or tag is not allowed to deploy to chrome-web-store | The run is not on `main` or a `v*` tag | Run it from `main`, or check the environment's rule |
| invalid_grant | The refresh token expired or was revoked | Make a new one ([OAuth refresh token](#oauth-refresh-token), step 3) |
| answered 401 | Google refused the access token | Check the sign in setup |
| answered 403, PERMISSION_DENIED | A wrong publisher or item id, the service account is not on the dashboard's Account page, or the signed in account is not a member of the publisher | Check the ids and the Account page |
| does not let in a Chrome Web Store copy yet, so nothing was sent | The release's app has no Store id (`STORE_EXTENSION_ID` is `null`) | [Step 3](#3-put-the-store-id-in-the-code), then the next release |
| lets in the Chrome Web Store id X, but CWS_ITEM_ID is Y | The code and the repository variable name different items | Correct the wrong one, then release again |
| The release is still a draft on GitHub | A release for the tag was drafted by hand, so the app is not out | Publish the release on GitHub, then re-run the failed jobs |
| Version X is PENDING_REVIEW or STAGED | A review is still open | Wait, or cancel it in the dashboard, then re-run the failed jobs |
| Version X, newer than Y, was submitted | An older release ran after a newer one | Nothing: the newer version goes on |
| answered 400 with a package or version error | The Store refused the zip, often because the version is not higher than its last one | Release a higher version |
| answered 400 to `:publish` after the upload | Often a visibility changed in the dashboard and never published by hand | Submit the uploaded version from the dashboard once. Later releases go through the API |
| The upload ended as FAILED | The Store could not read the package | The item's **Package** tab says why |
| Submitted for review, then a rejection email | A policy problem: the API does not say which | The item's **Status** tab and the email name it. Fix the listing and re-run that Release run's Store job (the same version is sent again), fix the code in a higher release, or appeal from the dashboard |

A Store copy that says "Chrome can't reach CreativeVault" runs against an app older than the one that knows its id: update the app.

## After the first approval

Once the Store version is published:

- Point people to the Store: the app's setup (its Set up Chrome step), the README's install steps, and the landing page's extension link. Until then they keep installing the unpacked copy.
- Tell people with the unpacked copy to remove it in `chrome://extensions` before they add the Store copy, so the Store copy gets the shortcut. They do not share settings, and the saves are in the library either way.

Before the first submission, know these review risks:

- `debugger` and `tabCapture` show the broadest install warnings and get a closer review. The justifications above name each call.
- Since 1 August 2026 the Store's policy asks that all data collection be disclosed prominently inside the extension, with the user's consent, not only in the listing and the privacy policy, also when the data stays on the device. The extension does this with its [consent screen](#consent-screen).
- The listing, the popup and the test instructions all say that the Mac app is needed, so reviewers do not take its absence for a broken extension.

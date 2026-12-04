/**
 * The Privacy and Terms pages (app/privacy, app/terms), as plain data so the copy rules in test/landing.test.mjs
 * read every sentence. Each sentence is checked against the code it describes: the website loads nothing from other
 * origins (out/_headers), the app and the extension have no account, no server and no analytics, the extension reads
 * a page only once capturing starts (activeTab), saves reach the app through Chrome's native messaging, and the
 * app's only own request is Open Library for books (apps/mac/Sources/CreativeVaultCore/Services/Books/OpenLibrary.swift).
 * The extension's storage is shared/storage.ts (consent, firstRunDone, lastSpace), content/controller.ts (pickSessions),
 * background/recording.ts (the recording tab, in session storage) and background/index.ts (what the shortcut or the menu
 * asked for before consent: the tab and the kind of action, in session storage). The Limited Use sentence is the one the
 * Chrome Web Store's User Data Policy asks for.
 * Drafted for the founder's review on 30 Nov 2026; not legal advice.
 */
import { LINKS } from "./site";

/** A run of text, or a link inside it. */
export type Inline = string | { text: string; href: string };

export type LegalDoc = {
  /** The page heading and the first part of the browser title. */
  title: string;
  /** The meta description. */
  description: string;
  /** The date the text last changed, as people read it. */
  updated: string;
  intro: Inline[];
  sections: { heading: string; paragraphs: Inline[][] }[];
};

const UPDATED = "30 November 2026";
/** The Privacy page changed after the Terms: other tabs, fonts and stylesheet requests, and what a save's pictures show. */
const PRIVACY_UPDATED = "3 December 2026";
const contact: Inline = { text: "hello@designcheer.com", href: LINKS.contact };
const repository: Inline = { text: "source repository on GitHub", href: LINKS.source };

export const PRIVACY: LegalDoc = {
  title: "Privacy",
  description: "What the CreativeVault website, Mac app and Chrome extension do with information: no account, no analytics, and your saves stay on your Mac.",
  updated: PRIVACY_UPDATED,
  intro: ["CreativeVault keeps your saves on your Mac. This page says, in plain words, what the website, the app and the Chrome extension do with information."],
  sections: [
    {
      heading: "Who is responsible",
      paragraphs: [["DesignCheer makes CreativeVault and runs this website. For any question about privacy, write to ", contact, "."]],
    },
    {
      heading: "This website",
      paragraphs: [
        ["The website sets no cookies, runs no analytics or advertising, and loads nothing from other websites."],
        [
          "It is hosted on Vercel. To send you a page, Vercel receives what every web server receives: your IP address, the name and version of your browser, the page you asked for and the time. Vercel keeps these request logs for a short time to run and protect the service, as its ",
          { text: "privacy policy", href: "https://vercel.com/legal/privacy-policy" },
          " explains. DesignCheer does not use them to follow or profile anyone. The legal basis is the legitimate interest in running a website that works and stays secure (GDPR, article 6(1)(f)).",
        ],
      ],
    },
    {
      heading: "Downloads",
      paragraphs: [
        [
          "Download for Mac and Get the Chrome extension open GitHub, where the app and the extension are published. GitHub's ",
          { text: "privacy statement", href: "https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement" },
          " applies there.",
        ],
      ],
    },
    {
      heading: "The app and the extension",
      paragraphs: [
        ["There is no account and nothing to sign in to. CreativeVault has no server: it never sends your saves, your library or how you use them to DesignCheer or to anyone else. It collects no analytics and sends no crash reports."],
        ["Your saves are files in a folder on your Mac, your library. If you keep that folder in iCloud Drive or Dropbox, that service syncs it under its own terms."],
        [
          "Before it reads any page, the extension shows a consent screen that says what it reads and keeps and where it goes. It reads nothing until you choose Agree there, and asks again when that changes. The extension reads a page only after you start capturing on it, and keeps nothing from your other tabs. Before a long screenshot, it asks Chrome whether DevTools is open on that tab; Chrome's answer lists your open tabs, and the extension keeps nothing from it. If a Motion recording stops because the tab reloaded or opened another page, the extension shows a notice on that next page to say nothing was kept. It saves the part you choose, with the files that part uses (pictures, fonts and styles), fetched from the addresses the page names: the website itself, or the services it loads them from, such as its image or font hosts. Those requests carry none of your cookies and not the address of the page you are on. Requests for fonts and stylesheets name the website you are on, without the page, as the page's own requests for them do. A link save also fetches the picture the page names for sharing, such as a video's thumbnail.",
        ],
        ["The extension hands each save to the CreativeVault app on the same Mac through Chrome's native messaging."],
        ["Each save keeps the address, title and icon of the page it came from and the time you saved it, and most saves keep a picture of the part you chose and a screenshot of the page as you saw it, so you can always find where it came from. All of it stays in your library."],
        ["The extension keeps a few small settings in Chrome's own storage on your Mac: whether you agreed to its consent screen, whether its first run is done, the space you saved to last and how many times you have started picking. While a Motion recording runs, it also keeps which tab is recording, until the recording ends. If you press its shortcut or choose Save selection to CreativeVault before you agree to the consent screen, it keeps which tab that was and what you asked for, never text from the page, until you answer the screen, and at the latest until Chrome closes."],
        ["CreativeVault's use of information received through Chrome's extension APIs adheres to the Chrome Web Store User Data Policy, including the Limited Use requirements."],
        ["The app goes online by itself for one thing only: when you look up a book, it asks Open Library (openlibrary.org) for the book's details and cover."],
        ["Copy for AI puts a save on your clipboard. What you paste into an AI chat goes to that service under its own terms; CreativeVault never sends anything to an AI service by itself."],
      ],
    },
    {
      heading: "Your rights",
      paragraphs: [
        [
          "DesignCheer holds no personal data from the app or the extension, so there is nothing there to see, export or delete: your library is yours, on your Mac. For the website's request logs, or any other question, write to ",
          contact,
          ". If you live in the European Economic Area or the United Kingdom, you can also complain to your data protection authority.",
        ],
      ],
    },
    {
      heading: "Changes",
      paragraphs: [["When this page changes, the date at the top changes with it, and every earlier version stays public in the ", repository, "."]],
    },
  ],
};

export const TERMS: LegalDoc = {
  title: "Terms",
  description: "The terms for the CreativeVault website, Mac app and Chrome extension: free software under the GNU GPL, with no warranty.",
  updated: UPDATED,
  intro: ["These terms cover this website and the CreativeVault app and Chrome extension. They are short, because the software is free."],
  sections: [
    {
      heading: "The software",
      paragraphs: [
        [
          "CreativeVault is free software from DesignCheer, released under the ",
          { text: "GNU General Public License", href: "https://www.gnu.org/licenses/gpl-3.0.html" },
          ", version 3 or later. You may use it for any purpose, read its code, change it and share it, under that licence. Its full text is in the LICENSE file of the ",
          repository,
          ".",
        ],
        ["As that licence says, the software comes with no warranty: it is given as it is, with no promise that it suits a purpose or works without errors, to the extent the law allows."],
      ],
    },
    {
      heading: "What you save",
      paragraphs: [
        ["Your library is yours. What you save from a website still belongs to whoever made it: fonts, pictures, code and designs keep their own licences. Use your saves within those rights, for example as reference and inspiration, and ask the owner before you reuse their work."],
      ],
    },
    {
      heading: "This website",
      paragraphs: [
        ["The examples on the home page are saves of designcheer.com, which DesignCheer owns, shown as the app writes them, to show what it does."],
        ["Names and marks of other products on this website, such as Chrome, macOS, Figma, Webflow, Claude, Gemini and Cursor, belong to their owners. CreativeVault is not made or endorsed by them."],
        ["The website is given as it is, and DesignCheer may change it or stop it at any time."],
      ],
    },
    {
      heading: "Liability",
      paragraphs: [
        ["To the extent the law allows, DesignCheer is not liable for any loss that comes from using this website or the software. Nothing in these terms takes away the rights you have as a consumer under the law of your country."],
      ],
    },
    {
      heading: "Contact and changes",
      paragraphs: [
        ["Questions about these terms: ", contact, "."],
        ["When these terms change, the date at the top changes with them, and every earlier version stays public in the ", repository, "."],
      ],
    },
  ],
};

# First Canopy Event Rentals

A mobile-first website and event planner for First Canopy Event Rentals.

**Website:** https://anthonyrlane.github.io/first-canopy/

## Experience

- Explore the collection of tents, tables, chairs and table covers.
- Plan a gathering with an animated, tent-aware event designer.
- Review an itemized estimate and start a rental request inside the builder.
- Save rental selections and local progress on the device.
- Continue planning offline after the first visit.

Rental requests currently open the visitor’s email app with an itemized request. Availability and booking confirmation are handled separately. No payment processor or live inventory system is connected. Saved progress does not store contact details.

## Development

Requires Node.js 22 or newer. There are no production package dependencies.

```sh
npm test
npm run build
npm start
```

The build produces `dist/`. GitHub Actions verifies and publishes that directory to GitHub Pages when `main` changes. Paths and PWA assets are relative to this repository’s Pages URL.

## Configuration

- `config.js`: business identity and request contact.
- `model.js`: rental rates and estimate calculation.
- `layout.js`: conceptual tent and furniture layout.
- `mobile.js` and `plan-store.js`: builder flow and device-local progress.
- `assets/`: site branding and collection photography.

The event scene is illustrative, not an engineered floor plan. Supplier imagery shows the product collection, not completed First Canopy installations.

In Build, rental equipment selections come first. The same live scene follows the options as the completed-plan preview; Estimate and rental details keep the preview hidden. Returning to Explore restores the scene to the landing page without resetting selections.

## Private partner workspace

`owners.html` is a separate mobile-first owner interface, linked from Login. It uses Supabase Auth, a dedicated Postgres schema with row-level access policies, and a private Storage bucket. Only the two provisioned owner memberships can read the inbox or files. Account identity and completion attribution come from the authenticated user, not a client-supplied name.

`backend/migrations/001_partner_inbox.sql` is the schema migration. Private seed decisions, price research, credentials and provisioning artifacts are deliberately not included in this public repository. Apply the migration and provision owner memberships before publishing the Login link. `owner-config.js` accepts only a project URL and public publishable key, never an admin key or password.

The customer PWA does not precache the partner pages or private API data. Partner conversations require a connection. Draft comments stay in the current page while a failed post can be retried; they are not represented as delivered offline.

### Password-only sign-in

The public login asks only for a password. `backend/functions/partner-login` routes it server-side through Supabase Auth and verifies the resulting owner membership; it does not store or bundle passwords. Deploy migration `002_partner_password_login_guard.sql` and the `partner-login` Edge Function before publishing the single-field UI. This login function accepts unauthenticated sign-in requests (`verify_jwt=false`) but verifies the supplied password itself; its server-only rate-limit RPC is not callable by anonymous or signed-in clients. Existing Supabase sessions and owner attribution remain unchanged.

### Decisions and thread asset libraries

Migrations `003_partner_votes_and_asset_labels.sql` and `004_partner_decision_choice_alias.sql` add owner-attributed votes and short lifecycle labels. Both owners can see each preference, change or clear only their own vote, and discuss disagreements. Votes never place an order or complete a task automatically. New topics can include optional one-choice-per-line decision options.

Attachments from a topic's events are collected into its Files & assets library. Images open in-page; private PDFs render with a locally bundled PDF.js 6.5.438 legacy browser build (Apache-2.0 license in `assets/partner`). The viewer has page controls and native share/save support. Documents and object URLs remain in page memory only and are cleared at logout. Neither the partner runtime nor its PDF renderer is precached by the customer PWA. Private originals and print files stay in Supabase Storage, not this repository.

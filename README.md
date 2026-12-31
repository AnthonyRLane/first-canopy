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

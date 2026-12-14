# Step 07b · Mini admin panel (Angular Material M3)

- **Linear:** TAS2-63 (step), TAS2-79 (screens).
- **Depends on:** 07. **Parallel with:** 08.

## Tasks
1. `admin/` Angular app: standalone, signals, `@angular/fire`, M3 theme from
   the app seed color, RTL Arabic, Cairo. Emulator in dev. Hosting config
   (deploy only by owner).
2. Login (Firebase Auth email/password), company switcher from
   `/users/{uid}/companies`.
3. Screens: company settings (`pricesIncludeVat`, `defaultVatRateBp`, receipt
   header/footer), branches, members + roles (invite, role, branches, reset PIN),
   devices (activate code/QR, revoke), categories, units, products (list,
   search, form with units/barcodes/branch prices, CSV import).
4. All writes through callables; reads with Firestore queries the Rules allow.

## Acceptance criteria
- [ ] Price changed in admin reaches a device via pull without app restart.
- [ ] A cashier account cannot open admin screens it has no permission for.
- [ ] CSV import of 500 products is validated and reports row errors.
- [ ] Component tests per screen; lint/test/build green; screenshots in PR.

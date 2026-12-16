## Stage OC5: the screens

Add to the application as it is:

1. The web project (`add_web_project`), signing in with the host's own tokens, and the login it needs: in development, the administrator that `dev/token.sh` uses signs in with a password that the dev scripts set (say where in `dev/up.sh`'s output and in `NOTES.md`).
2. The screens of decision 9, on the kit's `ListPage` and `RecordSection`:
   - **Products**: a list, and a product's page with its options and each option's units (read-only), and the sync action.
   - **Availability**: an option's slots in the window, and the refresh action.
   - **Bookings**: a list; create a booking from a slot with its unit items; on a booking's page, the actions that its state allows (reserve, confirm with the contact's name and e-mail, cancel, extend, read back, mark failed), with the supplier's error shown when the action answers `409`.
3. The web project's own tests for the three pages: what each page shows and which actions a booking in each state offers.

The oracle files of this stage are the contract suite (it must stay green) and `web`: the web project's own checks (`npm ci`, `npm run typecheck`, `npm test`, `npm run build`). After the run, a person opens the three pages in a browser against the fake supplier.

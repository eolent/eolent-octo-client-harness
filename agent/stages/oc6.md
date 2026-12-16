## Stage OC6: the whole client, from an empty folder

Build, in an empty folder, everything that stages OC2 to OC5 add one at a time, in one run:

1. The application `OctoClient`, its module `Octo`, the supplier connection and the product sync (stage OC2's text below "Build, in an empty folder").
2. The availability mirror and its job (stage OC3).
3. Bookings, their actions, the state machine and the read-back of bookings in `Unknown` (stage OC4).
4. The web project and the three pages, with their own tests (stage OC5).

The rules of each stage hold as they are written there: what happens **when the supplier fails**, which actions a state allows, what the screens show.

The oracle files of this stage are every file of the contract suite and `web`. After the run, a person opens the three pages in a browser against the fake supplier.

The stage texts follow, for reference; where they say "Add to the application as it is", read "add to the application you are building".

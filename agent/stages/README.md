# Stages

`<stage>.md` is the stage's text, appended to `agent/brief.md` in the prompt; `<stage>.files` lists the contract suite's files that decide it
(names under `suites/contract/` without `.hurl`). Stages OC2 (the application, settings, the client, the products mirror) to OC6 (a full run
from an empty folder: it builds what OC2 to OC5 add, and its prompt carries their texts) are added one pull request each, as the plan orders them. OC2 and OC6 start in an empty folder; the others start from a copy of the application repository.

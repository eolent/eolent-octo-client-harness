// A made-up catalogue in the shape of OCTO's GET /products (fields the client is expected to read; OCTO has many more).
// `offset`, `startTimes`, `capacity` and `freesale` drive the fake's availability and are not sent as such.
const unit = (id, type) => ({ id, internalName: id.replace(/_/g, " ").toLowerCase(), reference: null, type, restrictions: { minAge: 0, maxAge: 99 } });

export const products = [
  {
    id: "c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0001",
    internalName: "Harbour walk",
    reference: "HW",
    locale: "en",
    timeZone: "Europe/Prague",
    offset: "+01:00",
    availabilityType: "START_TIME",
    allowFreesale: false,
    instantConfirmation: true,
    defaultCurrency: "EUR",
    options: [
      {
        id: "DEFAULT",
        default: true,
        internalName: "Standard",
        reference: null,
        startTimes: ["09:00", "14:00"],
        capacity: 6,
        freesale: false,
        units: [unit("ADULT", "ADULT"), unit("CHILD", "CHILD")],
      },
    ],
  },
  {
    id: "c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0002",
    internalName: "Castle tour",
    reference: "CT",
    locale: "en",
    timeZone: "Asia/Tokyo",
    offset: "+09:00",
    availabilityType: "START_TIME",
    allowFreesale: true,
    instantConfirmation: true,
    defaultCurrency: "EUR",
    options: [
      { id: "MORNING", default: true, internalName: "Morning", reference: null, startTimes: ["09:00"], capacity: 2, freesale: false, units: [unit("ADULT", "ADULT")] },
      { id: "EVENING", default: false, internalName: "Evening", reference: null, startTimes: ["17:00", "19:00"], capacity: 10, freesale: true, units: [unit("ADULT", "ADULT"), unit("FAMILY_4", "FAMILY")] },
    ],
  },
  {
    id: "c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0003",
    internalName: "River cruise",
    reference: "RC",
    locale: "en",
    timeZone: "America/New_York",
    offset: "-05:00",
    availabilityType: "START_TIME",
    allowFreesale: false,
    instantConfirmation: true,
    defaultCurrency: "USD",
    options: [{ id: "DEFAULT", default: true, internalName: "Standard", reference: null, startTimes: ["11:00"], capacity: 40, freesale: false, units: [unit("ADULT", "ADULT"), unit("SENIOR", "SENIOR")] }],
  },
];

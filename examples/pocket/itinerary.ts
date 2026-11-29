export const itinerary = {
  title: "From Naples to the Alps",
  article: {
    lead: "Last time I went south for Naples. This summer I’m taking the slow way north.",
    body: "First, a few days by the water in Cinque Terre. Then Turin for the market at Porta Palazzo, and Courmayeur for a stretch of the Tour du Mont Blanc. I’m saving Milan for the journey east and Zermatt for the last few days. No plans for the final morning except a window seat."
  },
  tasks: [
    { id: "levanto", title: "Book a room in Levanto", done: false },
    { id: "turin-train", title: "Choose the train to Turin", done: false },
    { id: "hut", title: "Reserve a bunk near Courmayeur", done: false },
    { id: "trail-map", title: "Pack the Tour du Mont Blanc map", done: false },
    { id: "milan-night", title: "Find a small hotel in Milan", done: false },
    { id: "zermatt-train", title: "Save the train times to Zermatt", done: false }
  ]
} as const

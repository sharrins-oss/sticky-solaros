-- TALOS, Act 1: The Divide. Barris point of view.
-- Pure data: returns a table. Loaded by talos.lua with load(), so no functions in here.
--
-- scene fields:
--   place   header text            text    list of paragraphs (string, or {"para", when=cond})
--   enter   effects applied on arrival (once, not on resume)   enter_if  list of effects with when=cond
--   hud     "air" shows the suit air gauge in the header
--   next    shortcut for a single "Continue" choice (cont = custom label)
--   choices list of { label, to, when=cond, set={..}, clear={..}, clue="id", sync=n }
--   ending  true = last screen of the act
-- cond: a string or list of strings, all must hold. Inside a string: "a & b" and "a | b" ("|" binds loosest).
--       terms: "flag", "!flag", "sync>=3", "air<2", "trust>=3", "clues>=5"
-- Effects: set, clear, clue, sync=n, trust=n, air=n (deltas), air_set=n. Trust runs 0..5 (starts 2), air 0..12.
-- Entering a scene sets v_<sceneid>; entering it again also sets r_<sceneid> (revisit). A found clue sets clue_<id>. A paragraph starting with "~" has no blank line before it.
-- ASCII only (the device font is small and fixed).

return {
  title = "TALOS",
  act_name = "Act one: The Divide",
  start = "wake",

  clues = {
    dream     = "Johnson says he spent the whole sleep in engineering, fixing filters. Cryo is meant to be dreamless.",
    filters   = "Air filtration is running at 120 percent and nobody can say why.",
    echo      = "The ship's speakers repeat what I say, half a beat late.",
    rey_clean = "Rey's last report: the sensor returns were 'too clean'. He wanted to ask Danes if she heard it too.",
    knock     = "Three knocks, a pause, three more. Rey's beacon said he was below deck.",
    tracks    = "The dust fills in our crawler tracks behind us. Tidily.",
    vent      = "The vent at the command module breathed in time with Parker.",
    hatch     = "The hatch wheel turned for me, then stopped itself when Danes mouthed 'don't'.",
    route     = "The dust seemed to trace our route back to the ship.",
    danes_dreams = "Danes and Rey had the same cryodream: pressure, like being breathed on through glass. The filters ran double cycle on their own. Rey said the planet was too quiet.",
    descent      = "The landing failed on a fissure. It was Rey who recommended jettisoning the command bay. Danes told him not to separate until she gave the order.",
    danes_story  = "Danes says the separation caught Rey 'at the join'. She said it twice, word for word, like reading it off a card.",
  },

  scenes = {

    ---------------------------------------------------------------- WAKING
    wake = {
      place = "THE WAKING",
      text = {
        "The first sense to return is hearing. Before sight, before pain, before the ache of muscles thawing, comes music. A thin thread of piano drifting through the pods. Chopin. A nocturne.",
        "Your headset is still on. Your teeth ache. Somewhere close, someone is swearing.",
      },
      choices = {
        { "Pull the headset off", to = "wake2" },
        { "Keep listening a while", to = "wake_listen", sync = 1 },
      },
    },

    wake_listen = {
      place = "THE WAKING",
      text = {
        "You let it run. The piano rises and falls and under it there is another rhythm, slow and even, like a tide you can't quite hear.",
        "It might be the pods. It might be your own pulse. You decide it's the pods.",
        "'Hey, Barris,' someone calls. 'Try not to knock yourself out. We just got here.'",
      },
      next = "wake2", cont = "Open your eyes",
    },

    wake2 = {
      place = "THE WAKING",
      text = {
        "Amber light. The pod lid has fogged, then cleared, and you try to sit up. Your arms shake like a stranger's. You fall back against the side with a dull thud.",
        "Six months gone in a heartbeat, you told them, before sleep. It doesn't feel like a heartbeat. It feels like a long way down.",
        "'Fuck this,' you mutter, and try again.",
      },
      next = "bay", cont = "Get up",
    },

    bay = {
      place = "HYPERSLEEP BAY",
      text = {
        { "The bay smells of antiseptic and warm plastic. The deck isn't level. You can feel it in your knees. Johnson is propped on one elbow, Parker is rising stiffly from her pod, and Gray is already up, pouring a bottle of water over her shaved head.", when = "!r_bay" },
        { "The bay is quiet again, the pods ticking as they warm. The deck isn't level. You can feel it in your knees.", when = "r_bay" },
        "Through the open door at the far end, the command deck is full of raw light.",
      },
      choices = {
        { "Talk to Johnson", to = "johnson", when = "!v_johnson" },
        { "Talk to Gray", to = "gray", when = "!v_gray" },
        { "Talk to Parker", to = "parker", when = "!v_parker" },
        { "Go to the command deck", to = "deck" },
      },
    },

    johnson = {
      place = "HYPERSLEEP BAY",
      text = {
        "Johnson peels his headset off and squints. 'Jesus. What is this shit?'",
        "~He lies there blinking, trying to remember where he is. 'Bunks are still a crime against humanity,' he rasps. 'You look like hell, Leo.'",
      },
      choices = {
        { "Ask how he slept", to = "j_sleep" },
        { "Tell him to get up", to = "bay" },
      },
    },

    j_sleep = {
      place = "HYPERSLEEP BAY",
      text = {
        "'I don't sleep. I hibernate out of spite.' He frowns, and for once the joke doesn't land even for him.",
        "'Funny thing, though. I dreamed I was in the engineering bay the whole six months. Fixing filters. Smoking them.' He laughs it off. 'Probably the bunks.'",
        "You made a dream-suppression choice before you went under. You can't remember what it was.",
      },
      choices = {
        { "Tell him to get up", to = "bay", clue = "dream" },
      },
    },

    gray = {
      place = "HYPERSLEEP BAY",
      text = {
        "Gray crosses herself, lips moving. 'Light to breath, breath to dust, dust to light again.'",
        "She drops to the recovery station, calm as a cat. 'Eight percent starboard list,' she says without looking up. 'Something went wrong on the descent.'",
      },
      choices = {
        { "Ask about the air", to = "gray_air" },
        { "Leave her to it", to = "bay" },
      },
    },

    gray_air = {
      place = "HYPERSLEEP BAY",
      text = {
        "'The filters are running at a hundred and twenty percent,' she says. 'Residue, maybe. The planet is unclean.'",
        "She says it gently, the way you'd say a patient was tired. 'The system responds to belief, Leo.'",
        "'I'll stick to engineering,' you say. She smiles as if that were an answer too.",
      },
      choices = {
        { "Go back", to = "bay", clue = "filters" },
      },
    },

    parker = {
      place = "HYPERSLEEP BAY",
      text = {
        "Parker's hair is matted to her face, but her expression has already slipped into work mode. 'Command module's separated. No contact, no new logs. Long-range scanner is still down.'",
        "She doesn't smile. 'We're stable for now. That's what matters.'",
      },
      choices = {
        { "Ask about Danes and Rey", to = "parker_q" },
        { "Go back", to = "bay" },
      },
    },

    parker_q = {
      place = "HYPERSLEEP BAY",
      text = {
        "'Nobody's answered since descent,' Parker says. 'The last logs from the command deck are readable. Read them if you want. I'd like somebody to tell me they say something sensible.'",
      },
      choices = {
        { "Go back", to = "bay" },
      },
    },

    ---------------------------------------------------------------- COMMAND DECK
    deck = {
      place = "COMMAND DECK",
      text = {
        { "The door slides back with a hydraulic hiss. Light from the corridor beyond is too bright, too raw. Observation windows stand open on a blinding horizon of ochre. 'The ground,' someone says behind you. 'We're really here.'", when = "!r_deck" },
        { "The consoles glow green in the glare. Parker is at the navcom, not looking at you.", when = "r_deck" },
        "Diagnostics scroll across the main board. Oxygenation: stable. Deck Subprime-1: breach, locked out. Air filtration: 120 percent.",
      },
      choices = {
        { "Run the diagnostics", to = "diag", when = "!v_diag" },
        { "Read the command logs", to = "logs" },
        { "Look outside", to = "window", when = "!v_window" },
        { "Check Parker's long-range ping", to = "ping" },
      },
    },

    diag = {
      place = "COMMAND DECK",
      text = {
        "You pull up life support. Power banks fine. Stasis chambers fine. Flight CPU fine. Science CPU at 34 percent data integrity, maintenance required, which at least is the sort of problem you understand.",
        "'Filters at one-twenty,' you say aloud, mostly for the record.",
        "The speaker says it back. 'Filters at one-twenty.' Your own voice, half a beat late.",
        "You wait. It doesn't repeat.",
      },
      choices = {
        { "Run a lag test", to = "diag_lag", clue = "echo" },
        { "Let it go", to = "deck", clue = "echo" },
      },
    },

    diag_lag = {
      place = "COMMAND DECK",
      text = {
        "Latency: nominal. Buffer: nominal. Echo source: none found. Every line comes back perfect, and the perfection sits there on the screen like a held breath.",
        "You note it as a sync lag and move on. You do not feel moved on.",
      },
      choices = {
        { "Back to the deck", to = "deck", sync = 1 },
      },
    },

    logs = {
      place = "COMMAND LOGS",
      text = {
        "The archive is patchy. Four files open: the captain's last log, Rey's science report and two pieces of a descent audio transcript. Everything after that is marked RESTORING. A sixth entry is greyed out: DREAM RECALL, COMMAND KEY REQUIRED. Nothing from the captain since separation.",
      },
      choices = {
        { "Captain's log, Mission Day 2", to = "log_danes", when = "!v_log_danes" },
        { "Rey's science report", to = "log_rey", when = "!v_log_rey" },
        { "Descent audio, part 1", to = "log_descent", when = "!v_log_descent" },
        { "Descent audio, part 2", to = "log_audio", when = "!v_log_audio" },
        { "Close the logs", to = "deck" },
      },
    },

    log_danes = {
      place = "CAPTAIN'S LOG: DANES",
      text = {
        "CAPTAIN'S LOG, LAURA DANES. Mission Day 2, 11:37.",
        "~Pre-descent checks complete. Starboard thruster still drifts three degrees. Rey has been under the panels all morning fixing it by hand. Scans show no interference, no static, no noise. It's unnatural. Even the void hums, but Talos is silent.",
        "~Rey keeps saying the planet's too quiet. He jokes about ghosts.",
        "~Dreams again last night. The same pressure, like air moving through my chest that wasn't mine. When I woke the filters were running at double cycle. Rey swears he didn't touch them. I believe him.",
        "~We start descent in two hours. If we land clean, we get to stop dreaming about dust and breath and silence.",
        "Johnson dreamed he was in engineering. You dreamed nothing you can remember, and you are no longer sure that is better.",
      },
      choices = { { "Close it", to = "logs", clue = "danes_dreams" } },
    },

    log_descent = {
      place = "DESCENT AUDIO, PART 1",
      text = {
        "[Danes]: Okay, Rey, easing her down. Anything unusual?",
        "~[Rey]: Nothing yet. Rock and dust. Should hold.",
        "Thirty metres. Twenty. Fifteen. A dull thud, a rising hum. The ship lurches, metal groaning like something alive.",
        "[Rey]: Top starboard leg just sank two percent. Wait. Hollow area under the bedrock. Could be a fissure.",
        "~[Danes]: Re-firing stabilisers. Pulling back.",
        "A roar. Then silence. EVENT CHAIN: Explosion, landing rocket 7 offline. Hull breach, lower flight deck. Gyros: 2 percent tilt starboard.",
        "The transcript resumes. [Rey]: Hull flex. We're too heavy. If we jettison the command bay, the lower half might settle. [Danes]: You're recommending separation? [Rey]: If we don't, the stabilisers shear off. We can reconnect once we have orbit control. [Danes]: Prep the sequence. Don't initiate until my order.",
        "A pause. Heavy breathing, boots on metal. [Rey]: Just checking the lower clamps. There's a fine mist down here. [Danes]: Your vitals are spiking. [Rey]: It's just dirt and static, Laura. Feels like it's sticking to everything. Like it's magnetic.",
        "The file ends there. The next one starts mid-sentence.",
      },
      choices = { { "Close it", to = "logs", clue = "descent" } },
    },

    log_rey = {
      place = "SCIENCE REPORT: REY",
      text = {
        "SCIENCE REPORT, BENJAMIN REY. Pre-descent. Atmosphere near-Earth normal. Oxygen 19.2 percent. Possible organic distribution 1.2 percent, low confidence. The algorithm keeps flagging 'dynamic particulate'.",
        "PERSONAL NOTE: data feels wrong. Too clean. Usually there's noise. The air's sterile on paper, but the sensors hum like they're listening.",
        "RECOMMENDATION: ask Danes if she hears it too.",
      },
      choices = {
        { "Close it", to = "logs", clue = "rey_clean" },
      },
    },

    log_audio = {
      place = "AUDIO LOG (RESTORED)",
      text = {
        "[Rey]: Not debris. It's the dust. It's shifting uphill.",
        "~[Danes]: Wind shear?",
        "~[Rey]: There's no wind.",
        "Short silence. Then three slow, deliberate knocks. A pause. Three more.",
        "[Danes]: Rey, confirm your position.",
        "~[Rey]: Lower deck, beneath command bay.",
        "~[Danes]: Then what the hell is outside?",
        "The log cuts there. The last sound on it is soft, like breathing through sand.",
        "Below it, a status line: PART 3 OF 3: RESTORING, 62 PERCENT.",
      },
      choices = {
        { "Close it", to = "logs", clue = "knock" },
      },
    },

    window = {
      place = "COMMAND DECK",
      text = {
        "The plain is flat and pale, a sea of dust under a sun too close to trust. No wind. No horizon line you'd bet your life on.",
        "You breathe on the glass and watch the fog bloom and fade. Out on the plain the dust lifts in slow motion and settles again.",
        "You'd swear it settled a second after the fog cleared.",
      },
      choices = {
        { "Turn away", to = "deck" },
      },
    },

    ping = {
      place = "COMMAND DECK",
      text = {
        "Parker's long-range ping has returned a single faint signal to the southwest. Three kilometres. Life support running. No other readings.",
        "'The command module,' she says. 'It has to be. We take the crawler.' She turns. 'Barris, you're with me. Johnson, Gray, keep the air running and try not to baptise the ship.'",
      },
      choices = {
        { "Ask why you", to = "ping_why", when = "!v_ping_why" },
        { "Suit up", to = "suit" },
      },
    },

    ping_why = {
      place = "COMMAND DECK",
      text = {
        "'Because you can fix whatever's broken out there,' Parker says. 'And because you're the only one who hasn't made a joke yet.'",
        "It isn't quite a compliment. You take it as one.",
      },
      choices = {
        { "Suit up", to = "suit" },
      },
    },

    suit = {
      place = "PREP BAY",
      text = {
        "You seal the suit in stages. Each clasp sounds too loud. Gray hands you a hydration pack and a small, private smile. 'Breathe easy,' she says.",
        "Johnson salutes you with a spanner. 'Try not to die out there, kids.'",
      },
      choices = {
        { "Check Johnson's filter work", to = "j_filter", when = "!v_j_filter" },
        { "Take the crawler out", to = "crawler" },
      },
    },

    j_filter = {
      place = "PREP BAY",
      text = {
        "He's jury-rigged a bypass on the nearest intake with tape and optimism. It holds. 'See?' he says. 'No miracles required. Just chemistry.'",
        "You make a note to look at it properly when you're back.",
      },
      choices = {
        { "Take the crawler out", to = "crawler" },
      },
    },

    ---------------------------------------------------------------- THE DIVIDE
    crawler = {
      place = "THE DIVIDE",
      text = {
        "AUDIO LOG: DRECESS MISSION 4392. [Parker]: Ground vehicle checks complete. Navigation synced. [Gray]: GPS stable. Atmospheric density within tolerance. [Parker]: Departing for command module, 00:54 local.",
        "The ramp lowers with a groan. Light spills over scorched metal and the air shimmers. Parker drives. The GPS keeps flickering, coordinates drifting, correcting, drifting again.",
      },
      choices = {
        { "Talk to Parker about Danes", to = "crawler_danes", when = "!v_crawler_danes" },
        { "Ask about the Drecess contract", to = "crawler_drecess", when = "!v_crawler_drecess" },
        { "Watch the dust behind you", to = "crawler_watch", when = "!v_crawler_watch" },
        { "Say nothing and press on", to = "arrive" },
      },
    },

    crawler_danes = {
      place = "THE DIVIDE",
      text = {
        "'She's the best I've served under,' Parker says. 'She's not rash.' She glances at the navcom. 'So when she tells us to stay clear, I want to know what she knows.'",
      },
      choices = { { "Go on", to = "crawler_back", trust = 1 } },
    },

    crawler_drecess = {
      place = "THE DIVIDE",
      text = {
        "'We make the impossible habitable,' Parker says dryly. 'I read the contract. Emotional telemetry. Dream recall. All of it corporate property.' She doesn't look at you. 'Funny, the things you sign.'",
        "You think of the cryo bay, and the music, and whose idea that was.",
      },
      choices = { { "Go on", to = "crawler_back", trust = 1 } },
    },

    crawler_watch = {
      place = "THE DIVIDE",
      text = {
        "In the wake of the crawler the dust rises, drifts and settles. Not scattered, exactly. Behind you the tracks fill in slowly, one footprint of dust after another, like something tidying up.",
        "You say nothing. Parker doesn't look back.",
      },
      choices = { { "Face front", to = "crawler_back", clue = "tracks", sync = 1 } },
    },

    crawler_back = {
      place = "THE DIVIDE",
      text = { "The miles go by in silence, or what passes for it." },
      choices = {
        { "Talk to Parker about Danes", to = "crawler_danes", when = "!v_crawler_danes" },
        { "Ask about the Drecess contract", to = "crawler_drecess", when = "!v_crawler_drecess" },
        { "Watch the dust behind you", to = "crawler_watch", when = "!v_crawler_watch" },
        { "Press on", to = "arrive" },
      },
    },

    arrive = {
      place = "THE DIVIDE",
      text = {
        "The crawler crests the last rise at dusk, if dusk can exist on a planet with no real sky. Ahead, the command module lies half-buried in pale sediment, one side canted into the earth as if it had tried to burrow for safety.",
        "Its running lights still glow, green pulses through the hull seams, slow and even.",
        "'Visual confirm,' Parker says. 'Atmospheric trace shows 0.9 percent unknown particulate. Otherwise clean.'",
      },
      next = "dismount", cont = "Stop and dismount",
    },

    dismount = {
      place = "THE DIVIDE",
      hud = "air",
      enter = { air_set = 9 },
      text = {
        "You stop twenty metres out. Dust lifts around your boots and falls again in slow motion. No wind, no static, just the hiss of your suit recyclers.",
        "Your suit gauge reads nine. So does Parker's. Nobody says what happens at zero.",
        "Parker toggles the comm. 'Command module, this is Parker aboard the landing craft Mara. Do you read?'",
        "A long pause. Then a voice, faint, distorted, metallic.",
        "'This module is sealed. You are not to approach.'",
      },
      next = "danes_comm", cont = "'That's her.'",
    },

    danes_comm = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "'Captain Danes, we've located your beacon,' you say. 'We can extract you. The crawler's intact.'",
        "'Negative. Containment protocol in effect. Stay clear.'",
        "Parker steps closer, until her shadow falls across the hull. 'Captain, with respect, you don't have authority to quarantine yourself.'",
        "Behind the viewport, condensation blooms and clears. A figure moves, slow and deliberate. Laura Danes turns towards you. Pale, eyes ringed dark, helmet unsealed and hanging at her side.",
        "'Rey's gone,' she says. 'The separation caught him. He was too close to the join when the bolts blew. There was nothing left to recover.' The words are clipped. Rehearsed.",
      },
      choices = {
        { "Ask what's in the air", to = "danes_air", air = -1 },
        { "Ask about the knocking", to = "danes_knock", when = "clue_knock", air = -1 },
        { "Ask where Rey was when she separated", to = "danes_rey", when = "clue_descent", air = -1 },
        { "Tell her you're coming in", to = "danes_out", air = -1 },
      },
    },

    danes_rey = {
      place = "THE DIVIDE",
      hud = "air",
      enter = { clue = "danes_story" },
      text = {
        "'Captain. On the descent audio Rey was down at the lower clamps. Where was he when you separated?'",
        "A long pause. The line breathes. 'At the join,' Danes says. 'I told you. The bolts blew. There was nothing left to recover.'",
        "She says it exactly as she said it the first time. The same words, in the same order, as if she were reading them off a card.",
        "'Captain...' 'That is all I have,' says Danes.",
      },
      next = "danes_final",
    },

    danes_air = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "'Particulate in the vents,' she says. 'Not confirmed, but it's moving.'",
        "'Moving?'",
        "'Like it's alive.' She breathes unevenly. 'I've initiated isolation protocol.'",
      },
      next = "danes_final",
    },

    danes_knock = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "'Captain. Three knocks, a pause, three more. We heard it on Rey's log. His beacon put him below deck.'",
        "The line is silent for a long moment. 'It stopped when I stopped answering,' Danes says at last. 'Don't let it start again.'",
      },
      next = "danes_final",
    },

    danes_out = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "'We're coming in, Captain.'",
        "'No.' Her tone sharpens. 'If it's in the air, we can't afford a breach. You'd be bringing it home.'",
        "Parker looks at you. Neither of you has an answer to that.",
      },
      next = "danes_final",
    },

    danes_final = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "'Listen to me.' Her voice softens, almost pleading. 'If we don't have a containment chamber, I am the containment chamber. I'll use emergency stasis until you've confirmed atmospheric purity topside. When it's clear, you can wake me. If it's not...'",
        "A pause. The faint hum of life support bleeds through the channel. '...then you'll know what happened.'",
        "'Laura, please,' Parker says.",
        "'Suits at all times. Stay clear. That's an order. And don't open...'",
        "Her voice collapses into white noise, syllables folding over one another. Then silence.",
      },
      next = "hull", cont = "Try the auxiliary channel",
    },

    hull = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        { "'Already dead,' you say. 'Internal comms are looping.' The temperature on your wrist display swings between thirty and sixty Celsius, as if the module were breathing. Something in there is moving.", when = "!v_hull_circle & !v_hull_vent & !v_hull_hatch" },
        { "The module sits there, warm, patient. Where do you look?", when = "v_hull_circle | v_hull_vent | v_hull_hatch" },
        { "Your suit gives the first soft chirp of low air. Parker glances at her own wrist and says nothing.", when = "air>=2 & air<=4" },
        { "Your suit alarm is a steady chirp now. There is no air left to spend on anything but the walk home.", when = "air<2" },
      },
      choices = {
        { "Circle the hull (2 air)", to = "hull_circle", when = { "!v_hull_circle", "air>=2" }, air = -2 },
        { "Check the rear vent (2 air)", to = "hull_vent", when = { "!v_hull_vent", "air>=2" }, air = -2 },
        { "Look through the aft hatch (2 air)", to = "hull_hatch", when = { "!v_hull_hatch", "air>=2" }, air = -2 },
        { "We're done here", to = "hull_leave", when = "v_hull_circle | v_hull_vent | v_hull_hatch" },
      },
    },

    hull_circle = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "The module sheared from the main body at an angle, half its lower deck buried. Loose cables trail across the hull like veins, still pulsing faintly with power.",
        "You crouch at a maintenance panel and brush the dust away. Thermal trace: low but steady. Life support is running through this section. 'She's not alone?' Parker says. 'She has to be. Else who's with her?'",
        "From inside the hull comes a sound, dull, metallic, irregular. Three beats. Pause. Three again.",
        { "You know that rhythm. It was on Rey's log.", when = "clue_knock" },
      },
      choices = { { "Keep moving", to = "hull", clue = "knock" } },
    },

    hull_vent = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "The rear intake is half-choked with dust. The filters vibrate with a faint hum, exhaling ribbons of air that glitter like fine smoke.",
        "You watch them, and realise each pulse matches Parker's breathing. In. Out. She steps closer, and the motes hesitate mid-air, then drift towards her glove, clinging in delicate threads.",
      },
      choices = {
        { "Pull her back", to = "vent_pull" },
        { "Watch what it does (1 air)", to = "vent_watch", sync = 1, air = -1, when = "air>=1" },
      },
    },

    vent_pull = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "You take her wrist. The threads sag and fall away. 'Static,' Parker says. 'Charge.'",
        "Neither of you believes it.",
      },
      choices = { { "Go on", to = "hull", clue = "vent", trust = 1 } },
    },

    vent_watch = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "The threads climb her glove, delicate as frost, then lose interest and drift away. Parker lets out a breath. The vent exhales with her.",
        "'Barris,' she says quietly. 'Did you see that?'",
        "'Yeah.'",
      },
      choices = { { "Go on", to = "hull", clue = "vent" } },
    },

    hull_hatch = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "At the aft docking hatch the glass is cracked but intact. Parker leans in to look. The interior is clean. Too clean. No debris, no dust.",
        "Two helmets hang in the background, reflections caught in their visors. One of them turns slightly, as if nudged from behind. 'You see that?' you ask. 'Yeah.' The helmets settle.",
        "Danes's silhouette appears behind the glass, closer this time. Her mouth is moving, but the radio is dead. For a moment you think you see a second figure behind her. Taller. Black against black.",
      },
      choices = {
        { "Try the hatch wheel (2 air)", to = "hatch_try", air = -2, when = "air>=2" },
        { "Step back", to = "hull" },
      },
    },

    hatch_try = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "Your gloves find the wheel. It is warm. It turns a quarter turn without resistance, as though it had been waiting.",
        "Through the glass Danes's mouth forms a single word. You don't need the radio. Don't.",
        "The wheel stops. You haven't stopped it.",
        "'Barris.' Parker's hand closes on your arm. 'Barris, back off.' You let go. The wheel creaks a quarter turn back, tidy as a held breath.",
      },
      choices = { { "Step back", to = "hull", clue = "hatch", sync = 1, trust = -1 } },
    },

    hull_leave = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        { "Your suit alarm is chirping. Parker has been watching your gauge instead of the module.", when = "air<=1" },
        "'We're done here,' you say.",
        "Parker hesitates. 'We haven't checked the buried section.'",
        "'Which is why we're leaving. You heard her. Containment.'",
        "'She's alive, Barris. You don't just...'",
        "'You want to bring that back with us?'",
        "She doesn't answer. You start for the crawler, your footsteps muffled by dust.",
      },
      choices = {
        { "Look back (1 air)", to = "look_back", sync = 1, clue = "route", air = -1, when = "air>=1" },
        { "Don't look back", to = "ride_home" },
      },
    },

    look_back = {
      place = "THE DIVIDE",
      hud = "air",
      text = {
        "You look back. The command module is almost invisible now, just the faint glow of red lights beneath the dust, a slow pulse, like a signal or a heartbeat.",
        "Behind the crawler the air shimmers, as if the dust were tracing your route, cataloguing every deviation.",
        "'Next time,' Parker mutters, behind you, 'we do it by the book.'",
        "The phrase sounds like a prayer.",
      },
      next = "ride_home",
    },

    ride_home = {
      place = "THE DIVIDE",
      hud = "air",
      enter_if = { { when = "air<=1", trust = -1, set = { "air_scare" } } },
      text = {
        "The return journey is silent. The GPS flickers, drifting, correcting, drifting again.",
        "Halfway back you say, 'Could've been pressure hallucination.' Parker keeps her eyes on the horizon. 'She said it was in the air.' You glance at her. 'You believe that?'",
        "She doesn't answer.",
        { "You catch yourself breathing in time with the crawler's vents. You stop. It is harder to stop than it should be.", when = "sync>=3" },
        { "The suit alarm chirps all the way to the perimeter. Parker drives with one eye on your gauge. Neither of you mentions it.", when = "air<=1" },
        "At the ship's perimeter the crawler's sensors glitch, showing two signatures for a moment. One inside. One just behind you. Then it clears.",
        "With Danes unresponsive, protocol dictates command transfer. Parker takes command.",
      },
      next = "act_end", cont = "Go inside",
    },

    act_end = {
      place = "END OF ACT ONE",
      text = {
        "You log the day. Parker's report is calm and distant. Command module located. Hull intact. One survivor inside. Containment active. Possible contamination.",
        "You do not log the knocking.",
        { "You have the uneasy feeling of a man holding the pieces of a sentence.", when = "clues>=6" },
        { "The ship hums its steady hum around you. Slower than before? You can't say.", when = "sync>=3" },
        { "At the lock Parker gives you a small, real nod. Whatever comes next, she is with you.", when = "trust>=3" },
        { "Parker files her report without once meeting your eye. Something between you has gone quiet.", when = "trust<=1" },
        { "You came back with almost no air, and she knows it.", when = "air_scare" },
        "The breathing hour comes next.",
      },
      choices = {
        { "Continue: Act Two", to = "a2_start" },
        { "Back to the menu", to = "@menu" },
      },
    },
  },
}

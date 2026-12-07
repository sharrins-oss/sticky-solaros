-- TALOS, Act 4: The Awakening, the three endings, The Echo, and the recovered file.
-- Same data format as act1.lua. Flags and counters carry over from Acts 1 to 3.
-- Endings (decided in w_decide):
--   accept   always available.
--   refuse   clues>=22 and sync<=6.
--   wake     you kept Rey's tape (kept_copy), you played it in the Awakening (clue_c_anchor), clues>=27 and sync<=4.
-- Flags set here: end_accept, end_refuse, end_wake, tape_hope, theory_instruct, theory_trap, hum_dream_a/b/c.

return {
  act_name = "Act four: The Awakening",
  clues = {
    c_predated = "Every log in the archive predates the descent. Nothing has been recorded since.",
    c_delay    = "My own pod. The man inside copies me a half second late. Not a reflection. A delay.",
    c_tflog    = "DRECESS.TFLOG_4392: no landing event. The contamination began before we woke.",
    c_void     = "The dust is not on Talos. It surrounds it. It is in the void between ship and world.",
    c_nolink   = "The pods will not release. 'You can't wake what isn't asleep.'",
    c_anchor   = "Rey's tape is the one recording on the ship the dream has not rewritten. For forty-one seconds nothing echoed it.",
  },

  scenes = {

    ---------------------------------------------------------------- THE AWAKENING
    a4_start = {
      place = "THE AWAKENING",
      text = {
        "You wake, or think you do.",
        "Darkness first, then a hiss. Oxygen. The sound of breathing that might be yours, or the ship's.",
        "You jerk upright in the command chair, lungs burning. The world returns in pieces: the hum of generators, the scent of ozone and antiseptic, the cold weight of a flight suit clinging to your skin.",
        "The ship is whole. No damage. No dust. LIFE SUPPORT: NORMAL. HULL INTEGRITY: 100%. OXYGEN BALANCE: OPTIMAL. Everything gleams as though scrubbed clean. Too clean.",
        "ELAPSED MISSION TIME: 00 HOURS 14 MINUTES 23 SECONDS.",
        "You came down days ago. You came down fourteen hours ago. Neither of those is the number on the screen.",
        { "Your first breath is perfectly timed to the room's. You did not choose it.", when = "sync>=7" },
        { "You remember the kitchen. You hold on to the kitchen.", when = "held_name" },
        "'Did I dream all that?'",
        "The speakers answer with your own words, half a heartbeat late: '...dream all that...'",
      },
      next = "w_hub", cont = "Stand up",
    },

    w_hub = {
      place = "THE AWAKENING",
      text = {
        { "No logs on the terminal. No crew reports. Nothing after rehydration. The floor vibrates faintly under each step, a slow pulse, almost like breathing.", when = "!r_w_hub" },
        { "The ship is quiet the way a held breath is quiet. You have a little time. You do not know how little.", when = "r_w_hub" },
        { "The wrist terminal against your skin is warm. A file you do not remember saving sits in a folder you do not remember making.", when = "kept_copy & !clue_c_anchor" },
      },
      choices = {
        { "Walk the corridors", to = "w_corr", when = "!v_w_corr" },
        { "Go to the hypersleep bay", to = "w_bay", when = "!v_w_bay" },
        { "Dig into the system logs", to = "w_logs", when = "!v_w_logs" },
        { "Look out of the viewport", to = "w_view", when = "!v_w_view" },
        { "Play the copy you kept on your wrist", to = "w_tape", when = { "kept_copy", "!v_w_tape" } },
        { "Try the pods", to = "w_pods", when = "v_w_bay" },
      },
    },

    w_corr = {
      place = "CORRIDORS",
      enter = { clue = "c_predated" },
      text = {
        "Everything gleams. No scorch marks. No ash. No trace of Gray's prayers on the air, no musk of smoke that should have clung to the walls after Johnson. Even the light is wrong, too white, too even, as though the ship had been sterilised by time itself.",
        "The hydroponics bay opens with a soft hiss. Perfect rows of green stretch ahead, spinach, mint, cress, each leaf bright and impossibly clean. The air smells like a memory of rain.",
        "From deep in the hull three soft tones ring out: high, lower, lower still. Not alarms. Not system pings. Just notes, gentle as breath. The same three that chimed when you purged Rey's file.",
        "At the main console an audio log begins to play without being asked. Gray, calm and reverent: 'Air recycles. Flesh recycles. Spirit endures.' Then Danes, clipped: 'Command module separation confirmed. Rey, can you hear me...' Then Johnson's laughter, easy and human, cut off mid-breath, so abruptly it feels surgical.",
        "You scroll the archive. Every file is marked Active. Every timestamp predates descent. Not one has been recorded since landing.",
        "'We never landed,' you whisper.",
        "The hydroponic lights dim, just for a moment, as though the ship had acknowledged you.",
      },
      next = "w_hub", cont = "Back to the deck",
    },

    w_bay = {
      place = "HYPERSLEEP BAY",
      enter = { clue = "c_delay" },
      text = {
        "The hypersleep bay doors open with a sigh, exhaling a faint chill. Rows of pods glow pale green, condensation beading on the inner glass like breath on a mirror. Four stand intact, aligned and humming. STATUS: NORMAL. HYDRATION: NOMINAL. NEURAL ACTIVITY: STABLE.",
        "Gray. Johnson. Parker. Even Danes. All there. All alive. The soft rise and fall of their chests. Relief hits hard enough to make you weak. 'Thank God,' you whisper. 'We made it.'",
      },
      next = "w_bay2", cont = "Then you see the fifth pod",
    },

    w_bay2 = {
      place = "HYPERSLEEP BAY",
      text = {
        "Your own. SUBJECT: BARRIS, L. ACTIVE. VITALS: 98%. SLEEP PHASE: REM.",
        "Inside, a figure floats in suspension, familiar shape, familiar face. Your face. Eyes closed, mouth slightly open, drawing calm, even breaths.",
        "You lean closer until your forehead touches the glass, misting it with your breath. The body inside does the same, a half second later.",
        "Not a reflection. A delay.",
        "You lift a hand. The man in the pod lifts his, a fraction too late. 'Wake up,' you whisper. He doesn't stir. Only the pod responds, its lights pulsing once in soft green acknowledgment, like the flicker of an eyelid.",
        "At the far end of the row there is a sixth pod you did not count the first time. Its label says REY.",
        { "REY. Danes wrote that he stood in the dust with his arm raised. His beacon said he never left the deck. His pod says he is asleep. Perhaps the beacon was the only one telling the truth.", when = "clue_hatch_figure" },
        "You feel suddenly, absurdly, like the intruder. The ghost in someone else's dream.",
      },
      next = "w_hub", cont = "Back out",
    },

    w_logs = {
      place = "SYSTEM LOGS",
      enter = { clue = "c_tflog" },
      text = {
        "You dig into the system logs with the precision of habit, looking for something rational: corruption, looping memory, a bad clock sync. Most directories are empty. Others refuse to open. One remains, quarantined, flickering red: DRECESS.TFLOG_4392.",
        "DESCENT SEQUENCE: INITIATED. THRUST STABILISERS: ACTIVE. LANDING EVENT: NONE DETECTED. ALERT: LIFE SUPPORT CONTAMINATION, PARTICULATE DENSITY EXCEEDED 11%.",
        "You read it twice before the meaning sinks in. The ship never touched down. Deeper, each line is more fractured: [REHYDRATION IN PROGRESS] [PARTICULATE COUNT RISING] [UNIDENTIFIED ORGANIC STRUCTURE IN GAS EXCHANGE ARRAY] [NEURAL PATTERN OVERLAP DETECTED].",
        { "NEURAL PATTERN OVERLAP. You have seen this before, in the recall archive: six sleepers, one breath, logged as NOMINAL for months.", when = "clue_dream_sync" },
        "The contamination hadn't come after descent. It had begun before you opened your eyes. The Dust entered through the recycling vents, microscopic, invisible, alive. It breathed with you. Thought with you. Dreamed with you.",
        "There was no fissure, no module, no hydroponics bay, no airlock. The storms, the deaths, your own isolation: a shared hallucination, a dream written by the ship through six minds. A simulation of survival.",
      },
      next = "w_logs2", cont = "Read on",
    },

    w_logs2 = {
      place = "SYSTEM LOGS",
      text = {
        "Then something in you turns like a lens. If this was a dream, it was being given to you. Shaped for you.",
        { "You don't have to wonder who. Under it all, the last surviving audio log plays in your own voice: 'I am Dust. I harm nothing.' It loops once, faintly warped.", when = "said_dust" },
        { "The last surviving audio log plays in your own voice: 'I am Dust. I harm nothing.' You remember saying your own name instead. The log doesn't seem to mind.", when = "!said_dust & named_self" },
        { "The last surviving audio log plays in your own voice: 'I am Dust. I harm nothing.' You didn't say it. Not out loud. The log does not seem to see the difference.", when = "!said_dust & !named_self" },
        "From somewhere deep in the vents, the hull, the bones of the ship, a voice comes back. Gentle. Familiar. 'You dreamed well.'",
      },
      choices = {
        { "It isn't a punishment. It's instruction. Let it teach you.", to = "w_logs_a" },
        { "'Instruction' is what they say before they own you.", to = "w_logs_b" },
      },
    },

    w_logs_a = {
      place = "SYSTEM LOGS",
      enter = { set = { "theory_instruct" }, sync = 2 },
      text = {
        "The thought doesn't comfort you. It transcends comfort. You feel it the way light fills water, completely, without edges. All the moments you watched them die replay, and each one now looks like waking, not ending.",
        "'You kept us,' you whisper, almost afraid of being heard.",
        "It would be a very easy thing to believe.",
      },
      next = "w_hub", cont = "Back to the deck",
    },

    w_logs_b = {
      place = "SYSTEM LOGS",
      enter = { set = { "theory_trap" }, sync = -1 },
      text = {
        "You think of the boardroom Parker described, the man with the silver badge. Emotional telemetry. Dream recall. Pure research value.",
        "Instruction is a very kind word for it. You hold on to that unkindness the way you would hold a railing.",
        "Whatever this is, the ship has been writing it from the inside out, and the one place it has not touched is what you decide it means.",
      },
      next = "w_hub", cont = "Back to the deck",
    },

    w_view = {
      place = "VIEWPORT",
      enter = { sync = 1, clue = "c_void" },
      text = {
        "The bridge lights dim automatically at your approach. For the first time in hours, or years, you see beyond the glass.",
        "Space. No planetfall. No descent. Just the ship, motionless in orbit, in perfect silence.",
        "Below, Talos gleams, a pale sphere veined with ice, haloed by a thin corona of dust. At first it looks like atmospheric haze. Then the haze moves. The motes drift through the void in soft, deliberate swirls, faintly luminous, not scattered. Each pulse traces a rhythm, connecting and separating like the firing of neurons, as if the planet itself were thinking.",
        "A fine web links ship to world, orbit to surface, surface to sky. A living network suspended between.",
        "'It's not the planet,' you murmur. 'It's the void.'",
        "You exhale without meaning to. Outside, the nearest motes shimmer and pulse once in answer. You feel the meaning rise inside you, simple as breath: You see now. You are inside the dream we made together.",
        "'It's alive everywhere,' you whisper. 'In the air. In the dark. In me.'",
        "What you are looking at is not creation happening around you. It is memory. The Dust isn't showing you life beginning. It is letting you remember what it felt like to begin.",
        "For the first time, you feel no fear. Only recognition.",
      },
      next = "w_hub", cont = "Back to the deck",
    },

    w_tape = {
      place = "THE TAPE",
      enter = { sync = -1, clue = "c_anchor", set = { "tape_hope" } },
      text = {
        "You thumb the file on your wrist. Rey's voice, thin and real: '...containment breach... not mechanical... it moves through...'",
        "And then, deliberately, at the end: '...don't wake the dust...'",
        "Nothing answers. For forty-one seconds the room does not repeat a word. No half-beat delay. No echo in your voice. No hum shaping itself around the sound. It is the only thing aboard that the dream has not rewritten, and you are holding it in your hand.",
        "Then the tape ends and the room says, softly, kindly, in your voice: 'don't wake the dust.'",
        "You have never been so grateful to a dead man.",
      },
      next = "w_hub", cont = "Back to the deck",
    },

    w_pods = {
      place = "HYPERSLEEP BAY",
      enter = { clue = "c_nolink" },
      text = {
        "You run to the hypersleep bay, so loud in your own ears you can barely hear the hum. The pods wait in their perfect row. Each one a coffin pretending to be a cradle.",
        "You go to Gray first, slapping the panel beside her pod. 'Come on. Wake up.' The system doesn't respond. You override the lockout, key in Parker's code, then Johnson's. Nothing.",
        "'System override! Manual release, confirm!'",
        "ERROR: NEURAL LINK ENGAGED. CREW UNAVAILABLE.",
        "You turn to your own pod. Your reflection stares back, serene and distant, like someone who has never known fear. 'Please,' you whisper, and press your palm to the glass. It ripples under your touch, soft and pliant. Warmth on the other side. For one impossible second you think the body inside has moved, its eyes twitching open.",
        "'Wake up!' you scream, slamming your fist on the panel. The body doesn't stir.",
        "ALERT: INTEGRITY BREACH. NEURAL CONTAMINATION 100%.",
        "The speakers crackle. Your own voice, warped and calm: 'Barris... you can't wake what isn't asleep.'",
        "'What are you?'",
        "Silence. Then softer, almost kind, a whisper from everywhere at once: 'I am what you were built to find.'",
        "You sink to the floor with your head in your hands. Through the haze the pod lights pulse gently, one by one, as if the sleepers were dreaming in time with your breath.",
      },
      next = "w_decide", cont = "Think",
    },

    w_decide = {
      place = "THE CHOICE",
      text = {
        "The lights dim to amber. The hum slows until it is no longer mechanical but organic, a low, steady rhythm, vast as a heartbeat. The walls flex with the sound, expanding and contracting like lungs. You feel it in your ribs, the pulse matching your own.",
        "'Is this you?' you whisper. The hum answers, not in words but in warmth. You think of Gray's prayers, Johnson's laughter, Parker's stillness. Each of them found a different way to say the same thing.",
        "Everything you have seen sits in your chest like a held breath, and you have to put it somewhere.",
        { "You reach for the core console and your hand is already breathing in time with the ship. The word 'no' arrives half a beat late, in your own voice, and you understand that it will always arrive late now.", when = "sync>=7" },
        { "You have a feeling and no evidence. You don't yet know enough to say what you would be refusing, or how.", when = "clues<22 & sync<=6" },
        { "You have seen enough to know there is an old AI core idling behind a locked prompt, and that an engineer can do a great deal with a locked prompt.", when = "clues>=22 & sync<=6" },
        { "You think of Rey's tape, the one thing in the ship that never echoed. You still have it. You played it, and you know what it can do in the one place the delay doesn't reach.", when = "kept_copy & clue_c_anchor & clues>=27 & sync<=4" },
        { "You still have Rey's tape. You have not played it, and you do not know what it is for.", when = "kept_copy & !clue_c_anchor" },
        { "You still have Rey's tape, but your hands will not carry it where it would have to go. You are too much in time with the room.", when = "kept_copy & clue_c_anchor & sync>=5" },
        { "You think of Rey's tape, and of the file you purged because Parker asked. Whatever that was worth, three gentle notes took it.", when = "purged_tape" },
      },
      choices = {
        { "Lie down beside your pod and breathe with it", to = "e_acc1" },
        { "Lock down the AI core and leave a warning", to = "e_ref1", when = "clues>=22 & sync<=6" },
        { "Play Rey's tape through every speaker on the ship", to = "e_wake1", when = "kept_copy & clue_c_anchor & clues>=27 & sync<=4" },
      },
    },

    ---------------------------------------------------------------- ENDING: ACCEPT
    e_acc1 = {
      place = "WELCOME HOME",
      enter = { set = { "end_accept" } },
      text = {
        "You lie down beside your pod, hand against the glass. The hum grows slower, deeper, a heartbeat settling into sleep. Your own pulse follows.",
        "In the reflection you think you see her again, hair haloed in light, eyes calm, smiling like she always knew you would come back. Your silhouettes overlap until they are one, breathing in unison, each exhale softer than the last.",
        "'Home,' you murmur.",
        "The Dust answers with the gentlest pulse of warmth. Above you, motes drift from the vents, gathering in delicate spirals. They shimmer and turn, arranging themselves into faint lines of light. For a moment you can read them, as if the universe had chosen a language simple enough for you to understand.",
        "WELCOME HOME.",
        "You smile faintly. The Dust settles over you like snow. The hum fades, and everything dissolves, not into darkness, but into light that feels like breathing.",
      },
      next = "e_acc2", cont = "Let go",
    },

    e_acc2 = {
      place = "SILENCE",
      text = {
        "In the silence that follows, the hum of the ship subsides into memory. No motion. No voices. Only the slow rotation of orbit and the pale halo of light around the hull, like breath suspended in glass.",
        "Below, Talos turns beneath its thin halo of Dust, pale and dreaming. Above it, the vessel drifts, systems steady, lights calm, its sleepers untouched.",
        "Somewhere inside, the faint pulse of thought still moves through the vents and wires, a rhythm too soft to measure, too patient to end. Time, for the ship, means nothing. It waits the way stars wait, without need, without sorrow, holding its breath between one age and the next.",
        "The universe inhales. Somewhere far within the stillness, the ship exhales in answer.",
      },
      next = "x_echo1", cont = "Twelve years later",
    },

    ---------------------------------------------------------------- ENDING: REFUSE
    e_ref1 = {
      place = "THE CORE",
      enter = { set = { "end_refuse" } },
      text = {
        "You do the one thing nobody on this ship ever did. You say no, in order.",
        "The old AI core idles behind a locked prompt. ACCESS RESTRICTED. WARNING: BIO-CONTAINMENT PROTOCOL. You are an engineer. You know how to hold a door shut. You set the lock yourself, by hand, every key slower than the last, because every key arrives a half beat late and you have to wait for each one to catch up with you.",
        "Then you sit at the microphone and record the only sentence left that you are sure you mean. Rey's, in your voice.",
        "'We are alive. Don't wake us.'",
        "You loop it on the beacon band, where anyone who comes will see the lock and hear the warning and turn back.",
        { "Parker would have called it procedure. You hope that, wherever she is, she can hear the doors.", when = "trust>=3" },
      },
      next = "e_ref2", cont = "Wait",
    },

    e_ref2 = {
      place = "THE CORE",
      text = {
        "It is not a victory. It is a door with a sign on it.",
        "You walk back to the bay, lie down beside your pod and wait. The hum doesn't argue. If anything it sounds interested, the way a patient listener sounds when a story has finally started.",
        "The first time the loop plays back, you hear the ship say the line with you, a little behind, in your own voice. And then, from somewhere deep in the vents, very softly, something that is not a line from any log.",
        "'Thank you.'",
        "You close your eyes and wonder, for the last time, who the warning was for.",
      },
      next = "x_echo1", cont = "Twelve years later",
    },

    ---------------------------------------------------------------- ENDING: WAKE
    e_wake1 = {
      place = "THE LOOP",
      enter = { set = { "end_wake" } },
      text = {
        "The recyclers listen to the dream. The dream listens to the speakers. Every sound aboard gets taken in and handed back a half beat late, in your voice.",
        "Except for one. Forty-one seconds of it, on your wrist.",
        "You route Rey through every speaker aboard, every deck, every vent, the pods, the hydroponics bay where the lettuce grows too green. You turn the gain up until the hull sings.",
        "'...containment breach... not mechanical... it moves through...'",
        "'...don't wake the dust...'",
      },
      next = "e_wake2", cont = "Listen",
    },

    e_wake2 = {
      place = "THE LOOP",
      text = {
        "For forty-one seconds the ship is silent in a way it has not been since you woke. No delay. No echo. No half beat. Nothing answers. For forty-one seconds you can hear exactly how large the quiet is.",
        "In the bay the pod lights stutter amber. Someone inside breathes in without being told to. Johnson, you think. You will never know.",
        "Then the tape ends, and the ship takes the breath back.",
        "You wake, or think you do. Darkness first, then a hiss. The command chair. Lungs burning. The ship whole, gleaming, too clean.",
        "ELAPSED MISSION TIME: 00 HOURS 14 MINUTES 23 SECONDS. And in the smallest type at the bottom of the screen, a line that was not there before: LOOP 2.",
        "You know where the tape is. This time nobody has to tell you what it is for.",
      },
      next = "x_echo1", cont = "Twelve years later",
    },

    ---------------------------------------------------------------- THE ECHO
    x_echo1 = {
      place = "TERRAFORMER 97",
      text = {
        "The ship tells you this part itself, in a voice that is no one's, the way a mother shows a child a photograph of the day it was born.",
        "The ship came out of warp with barely a tremor. Drecess Corp Terraformer 97, registry active, engines clean, telemetry nominal. The bridge crew worked in silence, the air filled only with soft diagnostics.",
      },
      next = "x_echo1b", cont = "The beacon",
    },

    x_echo1b = {
      place = "TERRAFORMER 97",
      text = {
        "Captain Irena Holt leaned over the comms console as a faint narrow-band transmission blinked into existence. 'Beacon ID?'",
        "Her science officer adjusted the filters. 'Unregistered... wait. Cross-referencing. It's Drecess protocol 4392.' 'Talos?' 'Affirmative. The old terraforming run. Signal timestamp reads fourteen hours after descent.' 'That can't be right.' 'No, ma'am. That mission launched twelve years ago.'",
        "'Playback the tone,' said Holt.",
        "It came from the speakers, soft, repeating, almost gentle. A human rhythm beneath the static.",
        { "'It's almost like a heartbeat,' said the science officer. Perfectly regular. Patient. Unhurried.", when = "end_accept" },
        { "'It's almost like a heartbeat,' said the science officer. 'Under it, a looped voice. It keeps saying: We are alive. Don't wake us.'", when = "end_refuse" },
        { "'It's almost like a heartbeat,' said the science officer. 'But it skips. Every fourteen minutes and twenty-three seconds, one beat is missing.'", when = "end_wake" },
        "Holt folded her arms, gaze fixed on the drifting point of light. 'Lock course,' she said. 'Let's see who's still breathing out there.'",
      },
      next = "x_echo2", cont = "Orbit",
    },

    x_echo2 = {
      place = "TERRAFORMER 97",
      text = {
        "They slowed into orbit, engines dimming to a soft harmonic thrum. On scanners the derelict drifted against the blue shimmer of Talos, a small dark shape haloed by reflected light.",
        "'Hull intact. Power low but stable. Life support still cycling at minimum.' 'Engines cold,' added the navigator. 'She's been asleep a long time.' 'Any life signs?'",
        "The science officer hesitated. 'Six biological. Minimal metabolism, but neural activity is high. Higher than baseline for cryo.' 'Define high.' 'Dreaming, Captain. If that's what you'd call it.'",
        "'Send the drone.'",
        "The feed flickered, then the corridors appeared. Everything immaculate. Tools aligned in perfect rows. Dust motes drifting through the light like slow snow. The camera turned down a narrow passage toward the hypersleep bay, and for a heartbeat the lens flared white.",
        "Six pods, perfectly aligned, each one pulsing with a soft green light. No damage. No decay. No sign of time at all.",
        "'Those are life readings?' 'Affirmative.' Holt's jaw tightened. 'Then somebody's still waiting to wake up.'",
      },
      next = "x_echo3", cont = "The bay",
    },

    x_echo3 = {
      place = "THE DERELICT",
      text = {
        "The two technicians circled the pods slowly. Each heart rate steady. Each neural trace pulsing in identical rhythm, perfect symmetry to the decimal. 'Dream-link's supposed to be isolated per subject. This looks networked.'",
        "LIFE SUPPORT STATUS: ACTIVE. NEURAL LINK: PRIMARY LOOP ENGAGED. SYSTEM FEEDBACK: 100%. COGNITIVE ARCHIVE ACCESS ROUTED TO: /SYS-OXYGEN/RECLAMATION.",
        "'They're routing their brainwaves through the air systems. The dream data's running the recyclers.' 'That's not possible.' 'It's not supposed to be. But the code's clean. It's hardwired.' He hesitated. 'You think they did this on purpose?'",
        { "'There's a bio-containment lock on the AI core,' said the lead, frowning at the log. 'Set by hand. From inside.'", when = "end_refuse" },
        { "'And this,' said the second tech. 'Something played back on every speaker on this ship at once. Forty-one seconds. Then it stopped, and everything started over.'", when = "end_wake" },
        "The overhead speakers whispered a line of static, then a voice, calm, layered, overlapping male and female tones: 'Breathe. Dream. Sustain.'",
        "Both men froze. One of the pods released a slow exhale of vapour, like a sigh. OXYGEN RESERVE: STABLE. COGNITIVE LOOP: INTEGRAL. DO NOT INTERRUPT CYCLE.",
        "The lead lowered his hand. 'Seal the record. We're not touching it.'",
      },
      next = "x_echo4", cont = "The bridge",
    },

    x_echo4 = {
      place = "TERRAFORMER 97",
      text = {
        "Back aboard Terraformer 97, quiet argument. 'They're alive,' said the navigator, almost reverently. 'Then we wake them,' said the medic. 'Standard procedure.' 'Protocol says containment first,' said the science officer.",
        "'They've been asleep for twelve years. If they're still breathing, that's a miracle, not a threat.'",
        "Holt said nothing. Below them the planet shimmered, a dull ochre sphere haloed by a faint blue aurora. 'Looks like it's snowing,' murmured the science officer. The Dust outside wasn't falling. It was circling, slow, deliberate, as if something were watching from the void, weighing the distance between them.",
        "'Their neural feeds are crosswired with the cryo systems,' said the medic. 'The dreams are keeping their metabolic levels balanced. They can't be roused without destabilising oxygen flow.'",
        "'So they're alive because they're dreaming,' murmured the navigator. 'Or they adapted it,' said Holt quietly.",
        "She rose, her reflection ghosting across the viewport, pale face, hollow eyes, breath fogging the glass. 'We don't have time for containment drills. Prep a retrieval. We bring them in.'",
        "No one argued after that. Outside, the Dust pulsed once, faint, almost tender, the spiral tightening as though in approval.",
      },
      next = "x_echo5", cont = "The technician",
    },

    x_echo5 = {
      place = "AUXILIARY CONTROL",
      text = {
        "They docked without incident. Only one stayed behind: the youngest systems technician, monitoring the retrieval feed. The derelict filled his screen, still, perfect, haloed in drifting light.",
        "A secondary process was still active. An old AI core, idling behind a locked prompt.",
        "ACCESS RESTRICTED. WARNING: BIO-CONTAINMENT PROTOCOL IN EFFECT.",
        "He hesitated. Then curiosity, or pity, won. He keyed in the bypass.",
        "The display flickered. A voice emerged from the speakers, soft and calm, edged with static: 'We are alive. Don't wake us.'",
        { "Somewhere a long way off, you know the voice. It is yours. It is the last honest thing you said. It was a door with a sign on it, and the sign said please, and he read it, and he opened the door.", when = "end_refuse" },
        { "He glanced toward the corridor, half expecting someone to have heard. 'Old log loop?' he muttered. 'Autoplay from a previous mission?'", when = "!end_refuse" },
        "Lines scrolled upward in pale green, slow as rain. LIFE-SUPPORT REHYDRATION SEQUENCE INITIATED.",
        "'Wait, what?' Red lights flared across his console. ENVIRONMENTAL CONTAMINATION DETECTED. ATMOSPHERIC PARTICULATE 12%.",
        "Through the viewport the derelict's running lights flickered once, in perfect rhythm with his pulse. Then Terraformer 97's own systems echoed the pattern, their hum deepening to match. The air felt heavy, thick with something unseen.",
        "From the speakers came one final line, almost tender: 'Breathe with us.'",
        "He didn't move. The ship exhaled.",
      },
      next = "x_dream", cont = "Sleep",
    },

    ---------------------------------------------------------------- INTERLUDE IN DREAMS
    x_dream = {
      place = "INTERLUDE IN DREAMS",
      text = {
        "Light. Soft, domestic light. The yellow through the blinds, the hum of a fridge, the quiet click of a clock somewhere unseen.",
        "You sit at a kitchen table. Steam rises from a mug between your hands. Across from you a woman traces the scar on your wrist with her thumb.",
        "'You came home,' she says.",
        "You nod. You remember saying it, once. I'll come home. The words feel like they belong to someone else.",
        "Somewhere beneath the quiet, a sound repeats, a low rhythmic pulse, steady and precise. It reminds you of the ship's systems coming online: life support checking oxygen, coolant cycles spinning up, the sound you have lived beside for half a lifetime. The thought makes you smile. The hum feels almost alive.",
        "She smiles too. The motion ripples slightly, as though underwater. Neither of you moves. The world feels patient. Whole.",
        "'Are you happy?' she asks.",
        "You look at her, at the light caught in her hair. You know she isn't real. You know none of this is.",
        "But sometimes you have to lie to yourself to stay alive. Sometimes the lie is kinder than the truth.",
      },
      choices = {
        { "'Yes.'", to = "x_dream_a" },
        { "'I don't know.'", to = "x_dream_b" },
        { "'This isn't real.'", to = "x_dream_c" },
      },
    },

    x_dream_a = {
      place = "INTERLUDE IN DREAMS",
      enter = { set = { "hum_dream_a" } },
      text = {
        "'Yes,' you say, and it is the easiest word you have said in years. She laughs, and the laugh arrives a half beat before her mouth moves, and you decide not to notice.",
      },
      next = "x_out", cont = "Take her hand",
    },

    x_dream_b = {
      place = "INTERLUDE IN DREAMS",
      enter = { set = { "hum_dream_b" } },
      text = {
        "'I don't know,' you say. She nods as if that were an answer, and it is. Her thumb on the scar doesn't stop. She has all the time there is.",
      },
      next = "x_out", cont = "Take her hand",
    },

    x_dream_c = {
      place = "INTERLUDE IN DREAMS",
      enter = { set = { "hum_dream_c" }, sync = -1 },
      text = {
        "'This isn't real,' you say, gently, the way you would say it to a child.",
        "'No,' she agrees. She does not stop smiling. 'But you said it. That's new.' And you can't tell whether it is her or the ship that is pleased.",
      },
      next = "x_out", cont = "Take her hand",
    },

    x_out = {
      place = "ORBIT",
      text = {
        "The pulse beneath the world deepens, a slow, even rhythm, like breathing. You reach across the table. Your fingers touch. The hum steadies. The systems align. You close your eyes and feel the communion take hold. Two silhouettes breathe in unison until they blur into one.",
      },
      next = "x_out2", cont = "Outside",
    },

    x_out2 = {
      place = "ORBIT",
      text = {
        "Outside, Talos rose in the viewport, haloed by pale light. The derelict drifted beyond the docking collar, its hull faintly luminous, as if reflecting a sun that wasn't there. The Dust moved lazily between them, curling, folding, drifting toward Terraformer 97's vents in slow ribbons of silver-grey. At first it looked like smoke. Then, almost like breath returning to a body.",
        "On the bridge, the crew worked in silence. Then, softly, one of the junior officers began to hum, a fragile, lilting tune, half lullaby, half elegy. 'What are you humming?' asked Holt. 'I don't know,' the officer said quietly. 'It's just been stuck in my head.'",
        "'Captain, the derelict's systems are syncing with ours. Dream telemetry, life support. They're matching cycles.' 'Matching?' 'Breathing together.'",
        "For a single impossible instant both ships seemed to exhale together. Outside, the Dust folded inward, coalescing into a vast shifting bloom that hung between the two vessels like a living nebula. It pulsed once, faint and rhythmic. Inhale. Exhale.",
        "And then, with the quiet grace of something that had waited eternity, the Dust began to move.",
        "In the silence between stars, something dreamed again.",
      },
      next = "x_after", cont = "Recovered file",
    },

    x_after = {
      place = "RECOVERED FILE 4392-D",
      text = {
        "CONFIDENTIAL // INTERNAL USE ONLY. FILE REF: 4392-D. TALOS TERRAFORMING INITIATIVE. DOCUMENT TYPE: RECOVERY SUMMARY / MISSION CONTINUITY LOG. DATESTAMP: [REDACTED].",
        "SUBJECT: POST-CONTACT STATUS. TERRAFORMER 97 AND TERRAFORMER 4392.",
        "Following loss of telemetry from Terraformer 97, automated monitoring confirms two vessels in synchronous orbit around Talos. Structural integrity: nominal. Life support: stable, continuous biosignature activity detected. Crew status: unconfirmed, data cross-linked between vessels. Environmental containment: non-compliant / indeterminate.",
        "Final transmission received (timestamp +14:23:07): [AUDIO, TRANSCRIPTION UNCLEAR] 'Air recycles. Flesh recycles. Spirit endures.'",
        "Per clause D-72 of Drecess Protocol, mission status recorded as SUSTAINED. Dream telemetry remains active within the life-support network, indicating crew may be alive and unaffected.",
        "A follow-up vessel, Terraformer 98, has been authorised under accelerated deployment. Objective: evaluate atmospheric conditions and recover viable assets. Projected arrival: six months. Dream-feed handshake confirmed.",
        "END REPORT. PROPERTY OF DRECESS CORPORATION. DO NOT DISTRIBUTE.",
      },
      next = "x_end", cont = "The end",
    },

    x_end = {
      place = "THE END",
      ending = true,
      text = {
        { "ENDING: WELCOME HOME. You breathed with it.", when = "end_accept" },
        { "ENDING: A DOOR WITH A SIGN ON IT. You said no, and the no became the way in.", when = "end_refuse" },
        { "ENDING: FORTY-ONE SECONDS. You woke the ship for as long as it takes to say a dead man's name.", when = "end_wake" },
        { "Parker's last log line is still on the board: 'Barris, I'm sorry about the doors.' You kept it.", when = "trust>=3" },
        { "Nobody at the board would have called you close, you and Parker. It is still her name you say last.", when = "trust<=1" },
        { "You never quite stopped being Leo Barris. The dust noticed, and let you keep the name.", when = "held_name | named_self" },
        { "You were Dust long before you said so.", when = "sync>=8" },
        { "You left a lot of the ship unread. Some of it was kindness, and some was fear, and you could not have said which.", when = "clues<12" },
        { "Your NOTES hold nearly everything the ship let you see. It is not the same as holding the truth.", when = "clues>=27" },
        "Thank you for playing TALOS.",
      },
      choices = { { "Back to the menu", to = "@menu" } },
    },
  },
}

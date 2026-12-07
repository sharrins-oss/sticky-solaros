-- TALOS, Act 2: The Breathing Hour. Barris point of view. Gray's Trial and Johnson's High.
-- Same data format as act1.lua (see the header there). Flags and counters carry over from Act 1.
-- The "air" counter is reused as a countdown: hud "hours" shows HOURS n, hud "seal" shows SEAL n.
-- Flags set here: listened, ordered, tried_lock, ran, spoke_late, warned_gray, night_watch,
--                 j_drag, johnson_stash.

return {
  act_name = "Act two: The Breathing Hour",
  clues = {
    learning       = "Gray's last maintenance entry: 'Breathing feels easier today. Maybe the ship is learning.'",
    perfect        = "Every reading in engineering is perfect. Johnson hates it. So do I.",
    answering      = "At the breathing hour the vents answer Gray's prayer, a second voice, slightly out of phase.",
    parker_name    = "At 03:12 the command module's looping comm said Parker's name, in Parker's own voice.",
    sisters        = "Gray saw the Sisters in the Dust. They said there is no before. She said that was not what they taught.",
    late_grant     = "I tried to cut Gray's override. My command came back half a beat late, in my voice, as ACCESS GRANTED.",
    borrowed_voice = "I spoke Gray's prayer to her. The ship said it back in my voice and she took it for an answer.",
    deleted        = "Johnson deleted Gray's 'the ship is learning' line. The backup kept it.",
    smoke          = "Johnson's smoke would not disperse. It hung in ribbons and leaned toward the vents.",
    gray_dream     = "Gray's cryo dream: the Sisters told her she was never born, only exhaled, and put a wet cloth in her hand that she knew was the Dust. She has been collecting condensation on cloth ever since.",
    johnson_dream  = "Johnson's cryo dream: filters that fix themselves just behind his hands, a joint, and vents that lean toward the smoke like dogs. He laughed so hard he woke up. He isn't sure he did.",
    rey_voice      = "Rey dreamed of something practising his voice in the next room until it sounded more like him than he did. Danes dreamed the same pressure, breathed on through glass.",
    dream_sync     = "Drecess logged all six sleepers breathing in phase for most of the flight. The spec says isolated per subject. The status field says NOMINAL.",
    hatch_figure   = "Rey's beacon said he was twelve metres below the command deck. Something in a black-visored suit knocked at the hatch in his voice. Danes separated anyway. 'Forgive me.'",
    three_stories  = "Danes has told three versions of Rey's end: caught at the join, standing in the dust, and on the audio, below deck the whole time while something wearing his voice knocked.",
  },

  scenes = {

    ---------------------------------------------------------------- THE BREATHING HOUR
    a2_start = {
      place = "THE BREATHING HOUR",
      hud = "hours",
      enter = { air_set = 3 },
      text = {
        "Ship day two. The lighting panels climb from deep amber to the thin blue of day. You haven't slept so much as been switched off for a few hours.",
        "Parker is already at the navcom, running the log. Command module: no contact. Captain Danes: sealed in. The ship around her is perfectly well.",
        "'Rota,' she says without turning. 'Gray has the round. Johnson has engineering. You and I have the board at nine-forty. Until then, make yourself useful.'",
      },
      next = "morning", cont = "Start the morning round",
    },

    morning = {
      place = "THE BREATHING HOUR",
      hud = "hours",
      text = {
        { "The ship is awake in its small ways: a pump cycling, a fan ticking up a pitch. You have a few hours before the board.", when = "!r_morning" },
        { "The ship goes on being awake. Nothing in it needs you, and everything in it feels like it is watching.", when = "r_morning & air>=1" },
        { "Nearly nine-forty. Time to take your post.", when = "air<1" },
      },
      choices = {
        { "Read Gray's maintenance log", to = "m_log", when = { "!v_m_log", "air>=1" }, air = -1 },
        { "Check on Johnson in engineering", to = "m_johnson", when = { "!v_m_johnson", "air>=1" }, air = -1 },
        { "Find Gray on her round", to = "m_gray", when = { "!v_m_gray", "air>=1" }, air = -1 },
        { "Sit with Parker at the navcom", to = "m_parker", when = { "!v_m_parker", "air>=1" }, air = -1 },
        { "Open the dream-recall archive", to = "m_dreams", when = { "!v_m_dreams", "air>=1" }, air = -1 },
        { "Take your post", to = "post" },
      },
    },

    m_log = {
      place = "MAINTENANCE LOG",
      hud = "hours",
      text = {
        "GRAY, E. MAINTENANCE LOG.",
        "~Cycle 41: Filter housings cleaned. Condensation nominal.",
        "~Cycle 42: Housings cleaned. Collected condensation (cloth, unofficial, harmless).",
        "~Cycle 43: O2 variance stabilising. Breathing feels easier today. Maybe the ship is learning.",
        "Gray was never fanciful about numbers. If she wrote it, she meant it. You read the last line again and the cursor blinks after it, patient, as if waiting for the next.",
      },
      choices = { { "Close the log", to = "morning", clue = "learning" } },
    },

    m_johnson = {
      place = "ENGINEERING",
      hud = "hours",
      text = {
        "Engineering is dry and metallic, lit a shade too white. Johnson sits cross-legged under the oxygenator array with a spanner in one hand and a filter cartridge in the other. The machine exhales a steady hiss every few seconds.",
        { "Your tape job on the bypass is holding. He is quietly proud of it.", when = "v_j_filter" },
        { "The bypass he rigged on the intake is tape and optimism, and it holds.", when = "!v_j_filter" },
        "'Look at that,' he says, nodding at the board. 'Oxygen mix, pressure, flow. Every number perfect. Ten years of fixing air and I have never seen it do that.' He scowls. 'I hate it.'",
      },
      choices = {
        { "Ask how he's holding up", to = "m_johnson_talk" },
        { "Leave him to it", to = "morning", clue = "perfect" },
      },
    },

    m_johnson_talk = {
      place = "ENGINEERING",
      hud = "hours",
      text = {
        "'I'm fine. I'm always fine.' He turns the cartridge over. 'Gray was blessing the filters this morning, did you hear? I told her it couldn't hurt.' He laughs, and the laugh doesn't land. 'Between us, Leo, I've got a little something for the nerves. Stress relief. Don't tell the captain.'",
        "You tell him you didn't hear that. He grins like a man who has been forgiven in advance.",
      },
      choices = { { "Leave him to it", to = "morning", clue = "perfect", set = { "johnson_stash" } } },
    },

    m_gray = {
      place = "CENTRAL CORRIDOR",
      hud = "hours",
      text = {
        { "The central corridor is quiet, the vents sounding almost like wind. Gray moves barefoot in her socks, collecting droplets from the bulkheads with a square of woven cloth. She doesn't look round. 'The breathing hour,' she says. 'Come and listen, Leo, or don't, but don't stand in the doorway.'", when = "!r_m_gray" },
        { "Gray goes on collecting droplets, patient, her lips moving.", when = "r_m_gray" },
      },
      choices = {
        { "Listen with her", to = "m_gray_listen", when = "!v_m_gray_listen" },
        { "Tell her about the echo", to = "m_gray_echo", when = { "clue_echo", "!v_m_gray_echo" } },
        { "Ask about her creed", to = "m_gray_creed", when = "!v_m_gray_creed" },
        { "Leave her to it", to = "morning" },
      },
    },

    m_gray_listen = {
      place = "CENTRAL CORRIDOR",
      hud = "hours",
      text = {
        "You stand beside her. The vents breathe in, and out. Gray murmurs the Prayer of Breath, 'Air recycles. Flesh recycles. Spirit endures,' and when she stops there is a faint crackle in the ducts, delicate, rhythmic, a second voice speaking just out of phase with hers.",
        "Not words. Only the shape of breathing. Gray smiles like a woman whose faith has been answered. You tell yourself it's the fans.",
      },
      choices = { { "Say nothing", to = "m_gray", clue = "answering", sync = 1 } },
    },

    m_gray_echo = {
      place = "CENTRAL CORRIDOR",
      hud = "hours",
      text = {
        "'The speakers repeat what I say,' you tell her. 'Half a beat late.'",
        "'That isn't an echo, Leo,' she says gently. 'Echoes fade.' She touches her damp fingers to the vent, and the hush that follows feels exactly like attention.",
        "You wish you hadn't mentioned it.",
      },
      choices = { { "Go on", to = "m_gray", set = { "warned_gray" } } },
    },

    m_gray_creed = {
      place = "CENTRAL CORRIDOR",
      hud = "hours",
      text = {
        "'All things breathe,' she says. 'The stars inhale. The void exhales. Between them, we live.' She says it the way other people say their own name.",
        "'The Sisters taught me the universe wasn't born in fire. It was born in breath. To breathe is to remember.'",
        "'Remember what?'",
        "'That we were never alone in it.'",
      },
      choices = { { "Go on", to = "m_gray" } },
    },

    m_parker = {
      place = "THE NAVCOM",
      hud = "hours",
      text = {
        "Parker has not left the navcom. Her coffee is cold and untouched. 'I called the module all night,' she says. 'The comm kept looping. At 03:12 it said my name.' She finally looks at you. 'In my voice.'",
        "She holds your gaze a moment longer than is comfortable. 'I'm telling you because you won't make a face.'",
      },
      choices = {
        { "Offer to take tonight's watch", to = "m_parker_watch" },
        { "Tell her to get some rest", to = "m_parker_rest" },
      },
    },

    m_parker_watch = {
      place = "THE NAVCOM",
      hud = "hours",
      text = {
        "'Tonight's mine,' you say. 'Sleep.'",
        "Parker studies you as if checking a reading. 'Thank you,' she says, and it costs her something. 'I won't, but thank you.'",
      },
      choices = { { "Go on", to = "morning", clue = "parker_name", trust = 1, set = { "night_watch" } } },
    },

    m_parker_rest = {
      place = "THE NAVCOM",
      hud = "hours",
      text = {
        "'You should sleep,' you say.",
        "'I'll sleep when I know what's happening to my crew.' She turns back to the screen. It isn't unkind. It simply closes the subject.",
      },
      choices = { { "Go on", to = "morning", clue = "parker_name" } },
    },

    m_dreams = {
      place = "DREAM RECALL",
      hud = "hours",
      text = {
        { "Parker has put the command key on your terminal. 'Acting commander's privilege,' she says, not looking up. 'The contract says dream recall is Drecess property. I say it's theirs.'", when = "!r_m_dreams" },
        "DREAM RECALL ARCHIVE. Voluntary verbal recall taken at every wake, tagged by Drecess software for emotional valence. SPEC NOTE: DREAM-LINK ISOLATED PER SUBJECT. NO CROSS-CONTAMINATION EXPECTED.",
        "Six sleepers, six files. Five of them are not empty.",
      },
      choices = {
        { "Gray", to = "m_dr_gray", when = "!v_m_dr_gray" },
        { "Johnson", to = "m_dr_johnson", when = "!v_m_dr_johnson" },
        { "Danes and Rey", to = "m_dr_rey", when = "!v_m_dr_rey" },
        { "Your own", to = "m_dr_barris", when = "!v_m_dr_barris" },
        { "Parker", to = "m_dr_parker", when = "!v_m_dr_parker" },
        { "Close the archive", to = "morning" },
      },
    },

    m_dr_gray = {
      place = "RECALL: GRAY, E.",
      hud = "hours",
      text = {
        "SESSION 31 OF 34. Transcribed from verbal recall on waking.",
        "'A room made of breath. The Sisters stand at the walls, they are the walls. They are singing, but the song is only breathing in and out. They say: you were never born, you were exhaled. I say that isn't what you taught me. They say, we taught you that so you would stay small enough to hold. They put a cloth in my hand. It is wet. I know without being told that it is the Dust.'",
        "EMOTIONAL VALENCE: PEACEFUL. FLAG: RELIGIOUS CONTENT (REDACT FOR CLIENT).",
        "You think of her barefoot in the corridor, collecting droplets on a square of cloth. She wasn't being fanciful. She was following instructions.",
      },
      choices = { { "Close the session", to = "m_dreams", clue = "gray_dream" } },
    },

    m_dr_johnson = {
      place = "RECALL: JOHNSON",
      hud = "hours",
      text = {
        "SESSION 29 OF 34. Transcribed from verbal recall on waking.",
        "'Engineering. It's always engineering. I'm fixing the filters and they keep fixing themselves, just behind my hands. So I light one up, to see if it'll notice. The smoke goes up and the vents lean toward it like dogs. I say, go on then, and it takes a drag. I laughed so hard I woke up.' A pause on the recording. 'I don't think I did.'",
        "EMOTIONAL VALENCE: AMUSED. FLAG: SUBSTANCE REFERENCE (REDACT FOR CLIENT).",
        "He told you the same dream this morning as a joke about the bunks. In his own voice, on the file, it isn't a joke.",
      },
      choices = { { "Close the session", to = "m_dreams", clue = "johnson_dream" } },
    },

    m_dr_rey = {
      place = "RECALL: DANES AND REY",
      hud = "hours",
      text = {
        "FLAGGED: SHARED CONTENT. Taken separately, within twenty minutes of waking.",
        "DANES: 'Pressure. Like being breathed on through glass.'",
        "~REY: 'Same. Except it was practising my voice. Quietly, in the next room, getting the vowels right. I heard it say my name and it sounded more like me than I do.'",
        "Appended, in Danes's hand: 'Rey won't say more. Neither will I.'",
      },
      choices = { { "Close the session", to = "m_dreams", clue = "rey_voice" } },
    },

    m_dr_barris = {
      place = "RECALL: BARRIS, L.",
      hud = "hours",
      text = {
        "DREAM SUPPRESSION: ELECTED. EFFECTIVENESS: 0 PERCENT. RECALL: 1 sequence, 0 images, audio only. Waveform: breathing.",
        "ANALYSIS: Subject's respiration is phase-locked to GRAY, JOHNSON and PARKER from week 9 of transit. DANES and REY, woken first, lock within an hour of waking. SPEC NOTE: ISOLATED PER SUBJECT. OBSERVED: NOT ISOLATED. STATUS: NOMINAL.",
        "You elected suppression. It took you out of the dreams and left the breathing in.",
      },
      choices = { { "Close the file", to = "m_dreams", clue = "dream_sync", sync = 1 } },
    },

    m_dr_parker = {
      place = "RECALL: PARKER",
      hud = "hours",
      text = {
        "RECALL DECLINED BY SUBJECT. Initialled, in a hand you know.",
        "In the field marked reason someone has typed one word and deleted it. The undo history kept it. The word is: Mine.",
      },
      choices = { { "Close the file", to = "m_dreams" } },
    },

    ---------------------------------------------------------------- GRAY'S TRIAL
    post = {
      place = "THE BOARD",
      hud = "seal",
      enter = { air_set = 3 },
      text = {
        "Nine-forty. The environmental console glows green. Parker stands at your shoulder. Johnson's voice is a lazy murmur on the open comm, somewhere in engineering. Gray's biometrics trace a calm, even line across the board.",
        "Then the filtration graph twitches. Up. Up again. A spike of twenty percent in under a minute.",
        "Parker doesn't move. 'Barris. You have her.'",
      },
      next = "g1", cont = "Open Gray's channel",
    },

    g1 = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      text = {
        "Her channel opens on breathing. Slow, a little wet, close to the mic. 'Captain,' Gray says, 'the Dust is heavy in hydroponics.' Her voice trembles in a way that isn't fear. 'I think I can hear it. Not the fans. It's...' A pause. 'Oh.'",
        "On the board her heart rate climbs. Parker's hand is on your shoulder. Johnson has gone quiet. There is time for one thing.",
      },
      choices = {
        { "Order her out of the bay", to = "g1_order", air = -1 },
        { "Ask what she sees", to = "g1_ask", air = -1 },
        { "Lock hydroponics from here", to = "g1_lock", air = -1 },
      },
    },

    g1_order = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      enter = { set = { "ordered" } },
      text = {
        "'Gray, this is Barris. Leave the bay. Now. That's an order.'",
        "'Yes,' she says, as if to somebody else. Her breathing doesn't change. 'The breath is wrong,' she whispers.",
        "It isn't addressed to you.",
      },
      next = "g2",
    },

    g1_ask = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      enter = { set = { "listened" }, sync = 1, clue = "sisters" },
      text = {
        { "She stops, mid-breath. You never told her you read her recall. She looks at you for a long moment, and decides it does not matter.", when = "clue_gray_dream" },
        "'Gray. Tell me what you see.'",
        "'Light,' she says. 'In the air. They're singing, Leo.' A catch of breath. 'The Sisters. They say I've always been ready. That there is no before.'",
        "The line goes quiet. Then, small and stubborn: 'That isn't what they taught me. The First Breath is earned.'",
      },
      next = "g2",
    },

    g1_lock = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      enter = { set = { "tried_lock" } },
      text = {
        "You key the hydroponics lockout. The console considers it.",
        "LOCKOUT DENIED: OFFICER OVERRIDE IN PROGRESS.",
        "The ship hasn't refused you, exactly. Her name was on the board first.",
      },
      next = "g2",
    },

    g2 = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      text = {
        "The board flashes amber, then red. ENVIRONMENTAL OVERRIDE REQUESTED. OFFICER: GRAY.",
        "She is no longer in the bay. She is at the console in the central corridor, and her voice on the open channel is soft, almost tender. 'Let the breath of God cleanse the vessel. Let corruption be drawn out.'",
        "A siren begins to sound through the ship, one long inhalation followed by a shorter exhale. 'Gray!' Johnson's voice, half cough, half panic. 'Pressure's dropping, what the hell are you doing?'",
        "'Purification,' Gray says.",
      },
      choices = {
        { "Cut the override relay", to = "g2_relay", air = -1 },
        { "Say her own prayer to her", to = "g2_prayer", air = -1, sync = 1, clue = "borrowed_voice", set = { "spoke_late" } },
        { "Run for the corridor", to = "g2_run", air = -1, trust = -1, set = { "ran" } },
      },
    },

    g2_relay = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      enter_if = { { when = "clue_echo", clue = "late_grant" } },
      text = {
        { "You throw the relay. The panel clicks. A moment later the console answers in your own voice, half a beat late: 'Access granted.' The command you sent has come back as her permission. You understand it, and understanding it is no use at all.", when = "clue_echo" },
        { "You throw the relay. The panel clicks. RELAY: NOMINAL. Nothing has changed, and the board seems almost apologetic about it.", when = "!clue_echo" },
        "'It isn't listening,' Parker says quietly. 'Barris. It isn't listening to us.'",
      },
      next = "g3",
    },

    g2_prayer = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      text = {
        "'Gray,' you say. 'Air recycles. Flesh recycles. Spirit endures.' It's the only language she has left to hear.",
        "The channel goes quiet. Then, from the vents above your head, from every grille on the deck, comes your own voice, half a beat late and gentle: 'Air recycles. Flesh recycles. Spirit endures.'",
        "'I hear you,' Gray says, and she is crying.",
        "Parker looks at you. You can't tell whether you have helped her or handed her the key.",
      },
      next = "g3",
    },

    g2_run = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      text = {
        "You tear the headset off. 'Barris!' Parker shouts. 'If she vents the corridor you'll...' The hatch slams behind you.",
        "The klaxon follows you down the passage, inhale, exhale, inhale. Through the bay glass you can see her in the corridor beyond, small and barefoot, palm flat against the console, lips moving. Your wrist comm is still open. Eleven metres. Ten.",
      },
      next = "g3",
    },

    g3 = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      text = {
        { "The siren climbs. On the board, Gray lifts her head. The air around her shimmers, motes catching the red light like embers, moving in time with her breathing.", when = "!ran" },
        { "The siren climbs. Through the glass, Gray lifts her head. The air around her shimmers, motes catching the red light like embers, moving in time with her breathing.", when = "ran" },
        "Her eyes fill. 'I hear you,' she says, to somebody. One last chance, and you know it.",
      },
      choices = {
        { "Say her first name", to = "g3_name", air = -1 },
        { "Shout: abort the sequence", to = "g3_abort", air = -1 },
        { "Say nothing", to = "g3_silent", air = -1 },
      },
    },

    g3_name = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      text = {
        "'Estelle.' It is the first time you have used it. Her hand hovers above the key.",
        "'Thank you, Leo,' she says. 'For hearing me.'",
        "It isn't forgiveness. She isn't asking for any. She presses it.",
      },
      next = "g_vent",
    },

    g3_abort = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      text = {
        "'Abort the sequence, Gray! Abort!'",
        "'The ship must breathe freely,' she says over you, gently, the way one corrects a child. Her hand finds the manual override. You have never heard anyone sound so certain.",
      },
      next = "g_vent",
    },

    g3_silent = {
      place = "GRAY'S TRIAL",
      hud = "seal",
      text = {
        "You say nothing. You don't know what you would say. On the open channel there is only the siren and her breathing and, underneath, the ship's, patient, slower than hers, then exactly matching it.",
      },
      next = "g_vent",
    },

    g_vent = {
      place = "GRAY'S TRIAL",
      text = {
        "She hits manual override.",
        "The decompression strikes like a living thing. A single roar, and then the world peels open. Loose sheets and tools are dragged toward the widening gap, and Gray is in the middle of it, arms a little out, water still dripping from her fingers.",
        "'I'm not trying to die,' she says, quite clearly. 'I'm trying to make it right.'",
        { "The surge throws you against the glass. Through it you see her lifted from the floor, face turned up as if to sunlight.", when = "ran" },
        "Then the channel is only air going away. The bulkhead seals with a heavy thud that you feel in your teeth.",
      },
      next = "g_after",
    },

    g_after = {
      place = "THE BOARD",
      enter = { air_set = 2 },
      text = {
        { "Pressure stabilises. The deck hums with equalisation, a slow mechanical heartbeat. Parker has put her helmet on. She keeps her eyes on the readout though she already knows what it will say.", when = "!ran" },
        { "You make it back to the board on your knees. Parker is standing exactly where you left her, helmet on, her breathing loud on the comm. She doesn't mention that you left.", when = "ran" },
        "'Confirm life signs,' she says.",
        "You hesitate for too long. 'None.'",
        "'Manual override, initiated by Officer Gray,' you read, as gently as you can. 'No sign of interference. She entered her own code.'",
        "Johnson's voice comes faintly over the intercom, half static, half disbelief. 'Gray's dead? How? She was just talking to me.'",
        { "Your last transmission sits on the log a line above hers. The ship repeated it, half a beat late, in your voice. You don't play it back.", when = "spoke_late" },
        { "Your order is on the log, timestamped. It reads like the order of a man the ship has never once obeyed.", when = "ordered" },
        { "The denied lockout is on the log too. You tried. The log doesn't care.", when = "tried_lock" },
      },
      next = "g_after2",
    },

    g_after2 = {
      place = "THE BOARD",
      text = {
        "'What do I even write?' Parker says.",
        "'Write the truth. We don't know.'",
        "She nods. INCIDENT: Hydroponics decompression. OFFICER: Estelle Gray. STATUS: Deceased. CAUSE: Unknown. Possible system malfunction or cognitive failure.",
        "'She wasn't crazy,' Parker says. 'I know.'",
        "Through the sealed glass the mist thins. Among the drifting green fragments a faint shimmer hangs in the air, Dust, suspended like frost in sunlight, pulsing, slow, rhythmic, almost breathing.",
        "'She used to say everything was alive,' you say. 'Even air.'",
        "'Then maybe she was right,' Parker says.",
      },
      next = "afternoon", cont = "Seal the log",
    },

    ---------------------------------------------------------------- JOHNSON'S HIGH
    afternoon = {
      place = "THE LONG AFTERNOON",
      hud = "hours",
      text = {
        { "The ship adjusts, lights returning to their sterile white. But the rhythm of the hum has changed, slower and deeper, almost thoughtful. Nobody speaks of the hydroponics deck. There are two hours before the shift change, and four things you could do with them.", when = "!r_afternoon" },
        { "The hum goes on, patient, thoughtful.", when = "r_afternoon & air>=1" },
        { "The shift change is close. You have used the afternoon.", when = "air<1" },
      },
      choices = {
        { "Go down to engineering", to = "j_visit", when = { "!v_j_visit", "air>=1" }, air = -1 },
        { "Read Gray's log again", to = "a_log", when = { "!v_a_log", "air>=1" }, air = -1 },
        { "Stand a while with Parker", to = "a_parker", when = { "!v_a_parker", "air>=1" }, air = -1 },
        { "Check the archive restore", to = "a_restore", when = { "!v_a_restore", "air>=1" }, air = -1 },
        { "Wait for the shift change", to = "night" },
      },
    },

    a_log = {
      place = "MAINTENANCE LOG",
      hud = "hours",
      enter = { clue = "deleted" },
      enter_if = { { when = "!clue_learning", clue = "learning" } },
      text = {
        { "You open Gray's maintenance log. The last line is gone. Not corrupted, not lost: removed. The audit trail gives a time, 13:07 today, and a user, JOHNSON.", when = "clue_learning" },
        { "You open Gray's maintenance log. The audit trail shows a deletion at 13:07 today by JOHNSON. The backup still holds what he removed: 'Cycle 43: O2 variance stabilising. Breathing feels easier today. Maybe the ship is learning.'", when = "!clue_learning" },
        "You can guess why he did it. You read the line and couldn't stand it either.",
      },
      choices = { { "Close the log", to = "afternoon" } },
    },

    a_restore = {
      place = "COMMAND ARCHIVE",
      hud = "hours",
      text = {
        { "Parker left the command archive restoring overnight. Two things finished. Part 3 of the descent audio. And a file that is not audio at all: COMMAND MODULE LOG 4392-A, source Captain Laura Danes, manual entry, timestamp unverified.", when = "!r_a_restore" },
        { "The archive waits, its two finished files side by side. You have not decided what you think of either.", when = "r_a_restore" },
      },
      choices = {
        { "Play the descent audio, part 3", to = "a_part3", when = "!v_a_part3" },
        { "Read Danes's own report", to = "a_report", when = "!v_a_report" },
        { "Take it to Parker", to = "a_tell", when = { "v_a_part3", "v_a_report", "!v_a_tell" } },
        { "Close the archive", to = "afternoon" },
      },
    },

    a_part3 = {
      place = "DESCENT AUDIO, PART 3",
      hud = "hours",
      text = {
        "[Danes]: Proximity alarm's red. External contact at the airlock. Cross-reference suit beacon.",
        "~[Rey]: Beacon reads green. I'm still under the main deck. Twelve metres below your position.",
        "~[Danes]: Then who's at my door?",
        "Silence. Then three knocks, slow and deliberate, each heavier than the last. The airlock camera flares white and refocuses: a suited figure in the dust. Helmet black, reflective. The faceplate swirls faintly, like smoke behind glass.",
        "[Danes]: Your beacon still shows below deck. [Rey]: I'm telling you, I haven't moved.",
        "The figure raises a gloved hand and taps the glass. One, two, three. A voice, distant, distorted: 'Laura, let me in. It's cold out here.' [Danes]: Don't touch that door! [Rey, or something using his channel, two tones layered]: 'We're already home, Captain. You just have to breathe.'",
        "[Danes]: Security override. Initiate separation protocol, now. Rey, please, don't make me...",
        "SYSTEM: Command module separation confirmed. And then, quietly, to nobody: 'Forgive me.'",
      },
      choices = { { "Stop the playback", to = "a_restore", clue = "hatch_figure" } },
    },

    a_report = {
      place = "COMMAND MODULE LOG 4392-A",
      hud = "hours",
      text = {
        "Source: Captain Laura Danes. Post-separation manual entry. Timestamp unverified.",
        "Science Officer Rey sustained minor injuries: possible concussion, possible shock. He became erratic during containment. He reported movement beneath the surface, then began transmitting coordinates inconsistent with his stated position.",
        "I heard impacts on the hull, deliberate, rhythmic, while his channel showed him still below deck. I made visual contact at the lower hatch. His visor was opaque, face unreadable. He continued knocking after repeated orders to stand down. I initiated separation. Through the viewport I saw him standing in the dust, arm raised, then the clamps released. Rey presumed lost.",
        "Three accounts of one minute. On the radio she told you the bolts caught him at the join. In her log he is standing in the dust. On the audio his beacon never left the deck below.",
        "They cannot all be true. And she wrote him every time. She never once wrote it.",
      },
      choices = { { "Close the file", to = "a_restore", clue = "three_stories" } },
    },

    a_tell = {
      place = "THE NAVCOM",
      hud = "hours",
      enter = { trust = 1, set = { "told_parker_rey" } },
      text = {
        "Parker listens with her eyes shut. When you finish she is quiet for a long time.",
        "'She told me the bolts caught him,' she says. 'Three times. I wrote it in my own log.' She opens her eyes. 'So either she shut the hatch on something wearing his voice and left him below deck. Or she shut it on him and wrote it down differently.'",
        "'Which is worse?' you ask. 'I don't know,' says Parker. 'That's the problem.'",
        "'Don't tell Johnson. He'll make a joke, and then he won't sleep.'",
      },
      next = "a_restore", cont = "Back to the archive",
    },

    a_parker = {
      place = "THE NAVCOM",
      hud = "hours",
      text = {
        "Parker is still at the board. She hasn't sat down. 'I keep reading her last log,' she says. 'Over and over. Hoping the words change.' She rubs her eyes.",
        "'You'd tell me if I was losing it. Wouldn't you, Barris?'",
      },
      choices = {
        { "'I'd tell you.'", to = "afternoon", trust = 1 },
        { "Change the subject", to = "afternoon" },
      },
    },

    j_visit = {
      place = "ENGINEERING",
      hud = "hours",
      text = {
        "Engineering thrums like a tired heart. Johnson sits cross-legged under the oxygenator array with the spanner on the deck beside him and his hands not quite still.",
        "'She was the only one who actually gave a damn,' he says, without looking up. 'And she threw it away for a prayer.' The machine exhales once, as if in reply. Every reading on the board behind him is perfect.",
        "He fishes a small foil packet from his pocket, warm from his hand. 'Not official issue,' he says. 'Never was. To Gray.'",
      },
      choices = {
        { "Take a drag", to = "j_drag", sync = 2, set = { "j_drag" } },
        { "Tell him to put it out", to = "j_urge" },
        { "Ask him to come up to the deck", to = "j_come" },
      },
    },

    j_drag = {
      place = "ENGINEERING",
      hud = "hours",
      text = {
        "You take it. The first drag burns, the second steadies your hands. The smoke goes up in slow blue ribbons toward the vents and does not disperse. It hangs. It leans.",
        "'Funny thing about air,' Johnson says, eyes half closed. 'It listens.'",
        "At the edge of the haze, just out of focus near the consoles, there is a small barefoot figure with her arms folded. You look at her. You look away.",
        "'You see it too?' Johnson says quietly.",
        "'No,' you lie.",
      },
      next = "j_end",
    },

    j_urge = {
      place = "ENGINEERING",
      hud = "hours",
      text = {
        "'Put it out, Johnson.'",
        "'Stress relief,' he says. 'You should try it.'",
        "'You've been breathing the same air for four hours.'",
        "'It's the only air that's behaving.' He grins. The grin is real, and so tired it hurts to look at. The smoke curls toward the vents and doesn't thin. He doesn't put it out.",
      },
      next = "j_end",
    },

    j_come = {
      place = "ENGINEERING",
      hud = "hours",
      text = {
        "'Come up to the deck. Parker could use the company.'",
        "'Parker could use a drink,' he says. 'I can't leave the girls.' He pats the oxygenator. 'Somebody has to listen to them.'",
        "It's a joke, and you both know it isn't. His smoke drifts up from the packet and does not thin.",
      },
      next = "j_end",
    },

    j_end = {
      place = "ENGINEERING",
      hud = "hours",
      enter = { clue = "smoke" },
      text = {
        "Parker's voice crackles on your comm. 'Barris, I need you at the board.'",
        "Johnson waves you off with the spanner. 'Go. I'm fine. The numbers are perfect.'",
        "You go. You don't look back.",
      },
      next = "afternoon", cont = "Go back up",
    },

    night = {
      place = "THE NIGHT CYCLE",
      text = {
        "The lights drop to amber. Your shift ends and nobody sleeps. You are logging the day when the comm clicks.",
        "'Barris.' Parker's voice, very flat. 'Johnson's not answering.'",
        { "You can still taste the smoke.", when = "j_drag" },
        "You are already running.",
      },
      next = "night2", cont = "Reach engineering",
    },

    night2 = {
      place = "THE NIGHT CYCLE",
      text = {
        "The engineering hatch is sealed from inside. Parker is already there with the cutter. She hammers the plate with her fist. 'Johnson!'",
        "Silence. On the other side the hum is steady, even.",
        "'Together,' she says. You take the other edge, and the hatch gives.",
      },
      next = "discover", cont = "Force the hatch",
    },

    discover = {
      place = "ENGINEERING",
      text = {
        "When you and Parker force the hatch, the world inside is spotless. The machines hum at their usual pitch, the air faintly sweet from recycled filters.",
        "Johnson sits against the console, head tilted slightly as if listening to something you can't hear. His eyes are open, unfocused, a small contented smile frozen on his face. Beside his hand lies the half-burned joint, its ash forming a perfect grey ring on the deck.",
        { "You were sitting where he is sitting. You remember what the smoke did.", when = "j_drag" },
        { "You were here this afternoon. He told you he was fine.", when = "v_j_visit & !j_drag" },
        { "You didn't come down this afternoon. You had two hours, and you spent them somewhere else.", when = "!v_j_visit" },
        { "You read his dream this morning. He laughed so hard he woke up, he said, and he wasn't sure he had.", when = "clue_johnson_dream" },
        "Parker crouches, gloved fingers resting against his neck even though she knows. No pulse. Skin already cooling.",
      },
      next = "discover2", cont = "Check the readouts",
    },

    discover2 = {
      place = "ENGINEERING",
      text = {
        "'Heart failure,' you say quietly, scanning readouts that insist nothing went wrong. You sound unconvinced.",
        "'He was fine yesterday,' Parker says.",
        "Your voice comes out smaller this time, brittle. 'Everyone's fine. Until they're not.'",
        "She keys the recorder. 'Engineering bay secure. Found Johnson deceased. No environmental faults detected.' The console light flickers once, as if acknowledging her.",
        "You brush a sleeve across his chest to clear the thin dusting of ash. The motes lift and hang weightless between you, catching the glow of the warning lamps until they look like a field of stars.",
      },
      next = "discover3", cont = "Say it out loud",
    },

    discover3 = {
      place = "ENGINEERING",
      text = {
        "'Dust gets into everything,' Parker says, turning away.",
        "'Rey. Gray. Johnson,' you say, low, almost to yourself. 'Three dead in four days.' You swallow. 'And the captain's locked herself away.'",
        "She keys the recorder again, voice shaking but formal. 'Remaining crew to maintain shift rotation and full contamination protocol.'",
        "'You realise that's just us now.'",
        "She doesn't meet your eyes. 'If anyone else dies,' she says, 'I'm sealing the ship.'",
        "The recorder clicks off. Neither of you moves. The hum goes on, steady, contented, breathing for you both.",
      },
      next = "act2_end", cont = "Log the night",
    },

    act2_end = {
      place = "END OF ACT TWO",
      text = {
        "You log the night in the flat voice the manual wants. Two of you now.",
        { "Parker sleeps at the board with her hand within reach of yours. You both pretend not to notice.", when = "trust>=3" },
        { "Parker has stopped using your name. It is the quietest thing that has happened all week.", when = "trust<=1" },
        { "You have started matching your breathing to the ship's before you notice you are doing it.", when = "sync>=5" },
        { "You have a page of oddities and no theory to hang them on. The dust is patient. You are beginning to suspect that patience is the point.", when = "clues>=12" },
      },
      choices = {
        { "Continue: Barris Alone", to = "b_start" },
        { "Back to the menu", to = "@menu" },
      },
    },
  },
}

//! Short category titles.

/// Shortens verbose Hisnul Muslim category titles into crisp 1–3 word labels,
/// matching `Bayaan/utils/adhkarUtils.ts` (`TITLE_SHORTENINGS` + pattern fallback).
pub fn shorten_category_title(title: &str) -> String {
    let trimmed = title.trim();
    for &(full, short) in TITLE_SHORTENINGS {
        if full.eq_ignore_ascii_case(trimmed) {
            return short.to_owned();
        }
    }

    let mut s = trimmed.to_owned();
    for prefix in [
        "Invocations for ",
        "Invocation for ",
        "Supplications for ",
        "Supplication for ",
        "What to say when ",
        "What to say if ",
        "What to say upon ",
        "What to say before ",
        "What to say after ",
        "How to ",
        "The ",
    ] {
        if s.len() >= prefix.len()
            && s.is_char_boundary(prefix.len())
            && s[..prefix.len()].eq_ignore_ascii_case(prefix)
        {
            s = s[prefix.len()..].to_owned();
            break;
        }
    }

    // Strip parenthetical remarks
    let mut no_parens = String::with_capacity(s.len());
    let mut depth = 0u32;
    for ch in s.chars() {
        match ch {
            '(' => depth = depth.saturating_add(1),
            ')' => depth = depth.saturating_sub(1),
            _ if depth == 0 => no_parens.push(ch),
            _ => {}
        }
    }

    let fillers = ["the", "a", "an", "in", "of", "to", "for", "you", "your"];
    let mut words: Vec<String> = Vec::new();
    for raw_word in no_parens.split_whitespace() {
        let lower = raw_word.to_ascii_lowercase();
        if fillers.contains(&lower.as_str()) {
            continue;
        }
        if lower == "and" {
            words.push("&".to_owned());
        } else {
            let mut chars = raw_word.chars();
            if let Some(first) = chars.next() {
                let mut cap = first.to_uppercase().to_string();
                cap.push_str(&chars.as_str().to_lowercase());
                words.push(cap);
            }
        }
        if words.len() >= 3 {
            break;
        }
    }

    if words.is_empty() {
        trimmed.to_owned()
    } else {
        words.join(" ")
    }
}

// ── Exact Category Title Shortenings (`Bayaan/utils/adhkarUtils.ts`) ────────

const TITLE_SHORTENINGS: &[(&str, &str)] = &[
    (
        "Words of remembrance for morning and evening",
        "Morning & Evening",
    ),
    ("What to say before sleeping", "Before Sleep"),
    ("supplications for when you wake up", "Waking Up"),
    (
        "What to do if you have a bad dream or nightmare",
        "Bad Dreams",
    ),
    (
        "What to say if you are afraid to go to sleep or feel lonely and depressed",
        "Fear of Sleep",
    ),
    (
        "Invocation to say if you stir in the night",
        "Stirring at Night",
    ),
    ("Invocation for entering the restroom", "Entering Restroom"),
    ("Invocation for leaving the restroom", "Leaving Restroom"),
    ("What to say before performing ablution", "Before Wudu"),
    ("What to say upon completing ablution", "After Wudu"),
    ("What to say when leaving the home", "Leaving Home"),
    ("What to say when entering the home", "Entering Home"),
    ("Invocation for going to the mosque", "Going to Mosque"),
    ("Invocation for entering the mosque", "Entering Mosque"),
    ("Invocation for leaving the mosque", "Leaving Mosque"),
    (
        "What to say upon hearing the Athan (call to prayer)",
        "Hearing Adhan",
    ),
    (
        "Invocations for the beginning of the prayer",
        "Opening Prayer",
    ),
    ("Invocations during Ruki' (bowing in prayer)", "During Ruku"),
    ("Invocations for rising from the Ruki'", "Rising from Ruku"),
    ("Invocations during Sujood", "During Sujood"),
    (
        "Invocations for sitting between two prostrations",
        "Between Prostrations",
    ),
    (
        "Invocation for At-Tashahhud (sitting in prayer)",
        "Tashahhud",
    ),
    (
        "How to recite blessings on the Prophet after the Tashahhud",
        "Salawat in Prayer",
    ),
    (
        "Invocations after the final Tash-ahhud and before ending the prayer",
        "Before Salam",
    ),
    ("What to say after completing the prayer", "After Prayer"),
    (
        "Supplications for prostrating due to recitation of the Qur'an",
        "Sujood Tilawah",
    ),
    ("Invocations for Qunut in the Witr prayer", "Qunut"),
    (
        "What to say immediately following the Witr prayer",
        "After Witr",
    ),
    (
        "Invocation against the distractions of Satan during the prayer and recitation of the Quran",
        "Against Distraction",
    ),
    ("Invocation when getting dressed", "Getting Dressed"),
    ("Invocation when putting on new clothes", "New Clothes"),
    (
        "Invocations for someone who has put on new clothes",
        "Complimenting Clothes",
    ),
    ("What to say when undressing", "Undressing"),
    ("Invocations before eating", "Before Eating"),
    ("Invocations after eating", "After Eating"),
    ("Invocations for breaking the fast", "Breaking Fast"),
    (
        "Invocation for a family who invites you to break your fast with them",
        "Iftar Invitation",
    ),
    ("A dinner guest's invocation for his host", "For Host"),
    (
        "Invocation for someone who gives you drink or offers it to you",
        "Offered Drink",
    ),
    (
        "Invocation for someone who offers you food when you are fasting, which you decline",
        "Declining Food",
    ),
    ("Invocation for traveling", "Starting Travel"),
    (
        "Invocation for riding in a vehicle or on an animal",
        "Riding Vehicle",
    ),
    (
        "Glorifying and magnifying Allah on the journey",
        "During Journey",
    ),
    ("The traveler's invocation at dawn", "Traveler at Dawn"),
    (
        "Invocation for a layover (stopping along the way) on the journey",
        "Travel Stop",
    ),
    ("Invocation for entering a town or city", "Entering Town"),
    (
        "What to say upon returning from a Journey",
        "Returning Home",
    ),
    (
        "The resident's invocations for the traveler",
        "For Traveler",
    ),
    (
        "The traveler's invocation for the one he leaves behind",
        "Leaving Behind",
    ),
    (
        "Invocation for when your vehicle or mount begins to fail",
        "Vehicle Trouble",
    ),
    ("Invocations for when the wind blows", "Wind Blowing"),
    ("Invocation for when it rains", "When Raining"),
    ("Supplication after it rains", "After Rain"),
    ("Some invocations for rain", "Seeking Rain"),
    ("Invocation for the withholding of the rain", "Drought"),
    ("Invocation for when it thunder", "Thunder"),
    ("Invocation for sighting the new moon", "New Moon"),
    (
        "Invocation for when you see the first dates of the season",
        "First Fruits",
    ),
    ("spreading the greetings of Salam (Peace)", "Giving Salam"),
    ("Invocation for sneezing", "Sneezing"),
    (
        "Invocation for someone who does good to you",
        "Thanking Others",
    ),
    (
        "The Expiation of Assembly - Kaffaratul-Majlis",
        "Leaving Gathering",
    ),
    ("What to say while sitting in an assembly", "In Gatherings"),
    ("Invocations in times of worry and grief", "Worry & Grief"),
    ("Invocations for anguish", "Anguish"),
    ("Invocation for anger", "Anger"),
    ("Invocation for when tragedy strikes", "Tragedy"),
    (
        "What to say when something that pleases you happens",
        "Good News",
    ),
    ("What to say when surprised or startled", "Surprise"),
    ("What to say when you feel frightened", "Fear"),
    ("What to say when you feel a pain in your body", "Pain"),
    (
        "Invocations against the Devil and his promptings",
        "Against Shaytan",
    ),
    ("What to say to foil the devil's plots", "Foiling Shaytan"),
    ("Invocation for fear of Shirk", "Fear of Shirk"),
    ("The excellence of remembering Allah", "Excellence of Dhikr"),
    (
        "The excellence of asking for Allah's blessings upon the Prophet pbuh",
        "Excellence of Salawat",
    ),
    ("How the Prophet glorified Allah", "Glorifying Allah"),
    ("Repentance and seeking forgiveness", "Istighfar"),
    ("Istikharah (seeking Allah's Counsel)", "Istikharah"),
    ("Invocation for entering a market", "Entering Market"),
    ("Invocations for the setting of a debt", "Settling Debt"),
    ("Invocation for the groom", "For Groom"),
    (
        "Congratulations for new parents and how they should respond",
        "New Parents",
    ),
    ("Invocations for visiting the sick", "Visiting Sick"),
    (
        "Invocations for the dead in the Funeral prayer",
        "Janazah Prayer",
    ),
    ("Invocation for the bereaved", "Condolences"),
    ("Invocation for visiting the graves", "Visiting Graves"),
    ("What to say and do if you commit a sin", "After Sinning"),
    (
        "The pilgrim's announcement of his arrival for Hajj or Umrah",
        "Talbiyah",
    ),
    (
        "Invocation to be recited on the Day of Arafat",
        "Day of Arafat",
    ),
    (
        "How to reply to a disbeliever if he says Salam to you",
        "Responding to Salam",
    ),
    (
        "What to say to the disbeliever if he sneezes and praises Allah",
        "Others Sneezing",
    ),
    (
        "Invocation for someone who tells you I love you for the sake of Allah",
        "Love for Allah",
    ),
    (
        "Invocation for someone who tells you: May Allah bless you",
        "Receiving Blessing",
    ),
    (
        "Invocation for someone who says: May Allah forgive you",
        "Receiving Forgiveness",
    ),
    (
        "Invocation for someone you have spoken ill to",
        "After Backbiting",
    ),
    (
        "Invocation for someone who offers you a share of his wealth",
        "Offered Wealth",
    ),
    (
        "How a Muslim should praise another Muslim",
        "Praising Others",
    ),
    (
        "What a Muslim should say when he is praised",
        "Being Praised",
    ),
    (
        "What to say if you see someone afflicted by misfortune",
        "Seeing Misfortune",
    ),
    (
        "What to say when you fear you may afflict something with the evil eye",
        "Avoiding Evil Eye",
    ),
    (
        "Types of goodness and good etiquette for community life",
        "Community Etiquette",
    ),
    (
        "What to say if something happens to please you or to displease you",
        "Good or Bad News",
    ),
    (
        "Invocation for when something you dislike happens, or for when you fail to achieve what you attempt to do",
        "Disappointment",
    ),
    (
        "Invocation for when you find something becoming difficult for you",
        "Difficulty",
    ),
    (
        "What to say when you are fasting and someone is rude to you",
        "Rudeness While Fasting",
    ),
    (
        "What to say if you fear people may harm you",
        "Fear of Harm",
    ),
    (
        "Invocations for if you are stricken by in your faith",
        "Doubt in Faith",
    ),
    (
        "Invocation for Allah's protection from the False Messiah",
        "Against Dajjal",
    ),
    ("Invocation against evil portent", "Against Bad Omens"),
    ("Invocation against an enemy", "Against Enemy"),
    (
        "Invocations against the oppression of rulers",
        "Against Oppression",
    ),
    (
        "Invocations for when you meet an adversary or a powerful ruler.",
        "Meeting Adversary",
    ),
    (
        "Invocation upon hearing a dog barking in the night",
        "Dog Barking",
    ),
    (
        "Invocation upon hearing the cock's crow or the bray of a donkey",
        "Animals Calling",
    ),
    (
        "How to seek Allah's protection for children",
        "Protecting Children",
    ),
    (
        "Invocation (upon receipt of the loan) for someone who lends you money",
        "Receiving Loan",
    ),
    (
        "The groom's supplication on the wedding night or when buying an animal",
        "Wedding Night",
    ),
    (
        "Invocation to be recited before intercourse",
        "Before Intimacy",
    ),
    ("The reward for visiting the sick", "Reward of Visiting"),
    ("Invocations of the terminal ill", "Terminal Illness"),
    (
        "What to encourage the dying person to say",
        "For Dying Person",
    ),
    (
        "Invocation for closing the eyes of the dead",
        "Closing Eyes",
    ),
    (
        "Invocations for a child in the Funeral prayer",
        "Child Janazah",
    ),
    (
        "Invocation to be recited when placing the dead in his grave",
        "Placing in Grave",
    ),
    (
        "Invocation to be recited after burying the dead",
        "After Burial",
    ),
    (
        "Saying Allahu Akbar when passing the Black Stone",
        "At Black Stone",
    ),
    (
        "Invocation to be recited between the Yemenite Corner and the Black Stone",
        "Between Corners",
    ),
    (
        "Invocation to be recited while standing at Safa and Marwah",
        "Safa & Marwah",
    ),
    (
        "Supplication to be recited at the sacred area of Muzdalifah",
        "At Muzdalifah",
    ),
    (
        "Saying Allahu Akbar while stoning the three pillars at Mina",
        "Stoning Jamarat",
    ),
    (
        "What to say when slaughtering or sacrificing an animal",
        "Slaughtering",
    ),
];

"""Who walks the streets, and the movements they know. Names as in the Microsoft Rocketbox library."""
# name -> dressed for snow
CAST = {
    "Female_Adult_01": 0, "Female_Adult_04": 1, "Female_Adult_05": 1, "Female_Adult_07": 1, "Female_Adult_08": 0, "Female_Adult_09": 1,
    "Female_Adult_14": 1, "Female_Adult_15": 1, "Female_Adult_17": 0, "Business_Female_02": 1,
    "Male_Adult_03": 1, "Male_Adult_04": 1, "Male_Adult_05": 1, "Male_Adult_06": 0, "Male_Adult_07": 1, "Male_Adult_08": 0, "Male_Adult_10": 1,
    "Male_Adult_11": 0, "Male_Adult_12": 1, "Male_Adult_13": 1, "Male_Adult_16": 0, "Male_Adult_17": 1, "Delivery_Male_01": 1, "Business_Male_02": 1,
}
# movement -> [file for women, file for men, every how many frames one is kept]
MOVES = {
    "walk_a": ["f_walk_neutral_01", "m_walk_neutral_01", 1],
    "walk_b": ["f_walk_neutral_02", "m_walk_neutral_02", 1],
    "walk_c": ["f_walk_neutral_03", "m_walk_neutral_03", 1],
    "walk_fast": ["f_walk_fast_01", "m_walk_fast_01", 1],
    "walk_slow": ["f_walk_stroll_01", "m_walk_stroll_01", 1],
    "stand_a": ["f_idle_neutral_01", "m_idle_neutral_01", 4],
    "stand_b": ["f_idle_neutral_04", "m_idle_neutral_04", 4],
    "stand_c": ["f_idle_waiting_01", "m_idle_waiting_01", 4],
    "text": ["f_cell_phone_textmessage", "m_cell_phone_textmessage", 4],
    "talk_a": ["f_gestic_talk_neutral_01", "m_gestic_talk_neutral_01", 3],
    "talk_b": ["f_gestic_talk_relaxed_01", "m_gestic_talk_relaxed_01", 3],
    "sit_a": ["f_sit_chair_idle_neutral_01", "m_sit_chair_idle_neutral_01", 4],
    "sit_b": ["f_sit_chair_idle_relaxed_01", "m_sit_chair_idle_relaxed_01", 4],
    "shelter": ["f_umbrella_idle_01", "m_umbrella_idle_01", 4],
}
# movement -> [legs and body from, arms (and head) from, which bones]
MIXED = {
    "walk_text": ["walk_slow", "text", ("R Clavicle", "L Clavicle", "Neck")],
    "walk_shelter": ["walk_a", "shelter", ("R Clavicle",)],
}
KEPT = (["Pelvis", "Spine", "Spine1", "Spine2", "Neck", "Head"]
        + [f"{s} {b}" for s in "LR" for b in ("Clavicle", "UpperArm", "Forearm", "Hand", "Finger0", "Finger01", "Finger1", "Finger11", "Finger2", "Finger21", "Finger3", "Finger31", "Finger4", "Finger41")]
        + [f"{s} {b}" for s in "LR" for b in ("Thigh", "Calf", "Foot", "Toe0")])

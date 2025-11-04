local Constants = {}

Constants.SUITS = {"D", "C", "H", "S"}
Constants.SUIT_LABEL = {
    D = "♦",
    C = "♣",
    H = "♥",
    S = "♠",
    SJ = "小鬼",
    LJ = "大鬼"
}

Constants.RANKS = {
    "3", "4", "5", "6", "7", "8", "9", "10",
    "J", "Q", "K", "A", "2", "SJ", "LJ"
}

Constants.RANK_VALUE = {}
for index, rank in ipairs(Constants.RANKS) do
    Constants.RANK_VALUE[rank] = index
end

Constants.PHASE = {
    INIT = "init",
    DEAL = "deal",
    PLAY = "play",
    COMPLETE = "complete"
}

Constants.PATTERN_TYPE = {
    SINGLE = "single",
    PAIR = "pair",
    TRIPLE = "triple",
    TRIPLE_WITH_PAIR = "triple_with_pair",
    STRAIGHT = "straight",
    DOUBLE_SEQUENCE = "double_sequence",
    TRIPLE_SEQUENCE = "triple_sequence",
    BOMB = "bomb",
    STRAIGHT_FLUSH = "straight_flush"
}

Constants.PATTERN_PRIORITY = {
    [Constants.PATTERN_TYPE.SINGLE] = 1,
    [Constants.PATTERN_TYPE.PAIR] = 2,
    [Constants.PATTERN_TYPE.TRIPLE] = 3,
    [Constants.PATTERN_TYPE.TRIPLE_WITH_PAIR] = 3,
    [Constants.PATTERN_TYPE.STRAIGHT] = 4,
    [Constants.PATTERN_TYPE.DOUBLE_SEQUENCE] = 5,
    [Constants.PATTERN_TYPE.TRIPLE_SEQUENCE] = 6,
    [Constants.PATTERN_TYPE.BOMB] = 7,
    [Constants.PATTERN_TYPE.STRAIGHT_FLUSH] = 8
}

return Constants


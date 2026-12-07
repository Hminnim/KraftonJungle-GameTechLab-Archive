-- 적 및 조우 데이터베이스 (소유: C, 작업: STAGE-03).
-- jrpg_battle.lua / jrpg_battle_judge.lua / jrpg_evo_enemy.lua 가 참조한다.
-- 규약: Docs/JRPG_Contract.md 2장, Docs/design/Combat.md, Docs/design/Evolution.md
--   - 잡몹 9종 (HP 130~300, ATK 14~30, SPD 8~14)
--   - 기능 보스 9종 (HP 450~800, ATK 30~45, SPD 10~14, unlockFeature / bossException 포함)
--   - 최종 보스 1종 (수료 심사, HP 1000~1300, ATK 40~55, SPD 12, 3페이즈 hp_phase)
--   - 모든 패턴: warnLeadMs >= 500, 연타 간격 >= 350ms, fire 속성은 ALL_CELLS 금지

local ENEMY_DB = {
    -- ========================================================================
    -- 스테이지 1~9 잡몹 (9종)
    -- ========================================================================
    s1_mob_wire = {
        id            = "s1_mob_wire",
        name          = "와이어프레임 병정",
        stage         = 1,
        kind          = "mob",
        maxHp         = 130,
        atk           = 14,
        spd           = 8,
        scale         = 0.90,
        isBoss        = false,
        patternSelect = "cycle",
        introMsg      = "단색 도형으로 이루어진 와이어프레임 병정이 앞을 막아섰다!",
        patterns = {
            {
                id         = "s1_wire_jab",
                name       = "단순 찌르기",
                targetRule = "random",
                warnLeadMs = 620,
                hits = {
                    { timeMs = 850, cells = "SINGLE", dmgMult = 1.00, telegraph = { "grid" }, element = "none" },
                },
            },
            {
                id         = "s1_wire_slam2",
                name       = "세로 내려찍기 2연타",
                targetRule = "random",
                warnLeadMs = 600,
                hits = {
                    { timeMs = 850,  cells = "VERTICAL", dmgMult = 0.80, telegraph = { "grid" }, element = "none" },
                    { timeMs = 1550, cells = "SINGLE",   dmgMult = 0.95, telegraph = { "grid" }, element = "none" },
                },
            },
        },
    },

    s2_mob_stripe = {
        id            = "s2_mob_stripe",
        name          = "줄무늬 정찰병",
        stage         = 2,
        kind          = "mob",
        maxHp         = 145,
        atk           = 16,
        spd           = 9,
        scale         = 0.95,
        isBoss        = false,
        patternSelect = "cycle",
        introMsg      = "공격 방향 무늬를 띤 줄무늬 정찰병이 다가온다!",
        patterns = {
            {
                id         = "s2_stripe_vert2",
                name       = "세로 줄무늬 2연격",
                targetRule = "random",
                warnLeadMs = 600,
                hits = {
                    { timeMs = 820,  cells = "VERTICAL", dmgMult = 0.80, telegraph = { "grid", "pattern" }, element = "none" },
                    { timeMs = 1480, cells = "VERTICAL", dmgMult = 0.95, telegraph = { "grid", "pattern" }, element = "none" },
                },
            },
            {
                id         = "s2_stripe_mix2",
                name       = "교차 무늬 돌진",
                targetRule = "random",
                warnLeadMs = 580,
                hits = {
                    { timeMs = 800,  cells = "SINGLE",    dmgMult = 0.80, telegraph = { "grid", "pattern" }, element = "none" },
                    { timeMs = 1460, cells = "ALL_CELLS", dmgMult = 1.00, telegraph = { "grid", "pattern" }, element = "none" },
                },
            },
        },
    },

    s3_mob_hopper = {
        id            = "s3_mob_hopper",
        name          = "입체 도약병",
        stage         = 3,
        kind          = "mob",
        maxHp         = 165,
        atk           = 18,
        spd           = 10,
        scale         = 1.00,
        isBoss        = false,
        patternSelect = "cycle",
        introMsg      = "3D 공간을 가로지르는 입체 도약병이 뛰어올랐다!",
        patterns = {
            {
                id         = "s3_hop_sweep2",
                name       = "수평 쓸기 2연타",
                targetRule = "random",
                warnLeadMs = 580,
                hits = {
                    { timeMs = 820,  cells = "HORIZONTAL", dmgMult = 0.85, telegraph = { "grid", "pattern" }, element = "none" },
                    { timeMs = 1460, cells = "VERTICAL",   dmgMult = 0.95, telegraph = { "grid", "pattern" }, element = "none" },
                },
            },
            {
                id         = "s3_hop_cross3",
                name       = "상하좌우 3연격",
                targetRule = "random",
                warnLeadMs = 560,
                hits = {
                    { timeMs = 780,  cells = "SINGLE",     dmgMult = 0.65, telegraph = { "grid", "pattern" }, element = "none" },
                    { timeMs = 1340, cells = "HORIZONTAL", dmgMult = 0.75, telegraph = { "grid", "pattern" }, element = "none" },
                    { timeMs = 1920, cells = "VERTICAL",   dmgMult = 0.90, telegraph = { "grid", "pattern" }, element = "none" },
                },
            },
        },
    },

    s4_mob_echo = {
        id            = "s4_mob_echo",
        name          = "공명 척후병",
        stage         = 4,
        kind          = "mob",
        maxHp         = 185,
        atk           = 20,
        spd           = 11,
        scale         = 1.00,
        isBoss        = false,
        patternSelect = "cycle",
        introMsg      = "날카로운 예고음을 울리며 공명 척후병이 덮쳐온다!",
        patterns = {
            {
                id         = "s4_echo_beat2",
                name       = "박자 2연타",
                targetRule = "random",
                warnLeadMs = 560,
                hits = {
                    { timeMs = 800,  cells = "VERTICAL",   dmgMult = 0.80, telegraph = { "grid", "audio" }, element = "none" },
                    { timeMs = 1360, cells = "HORIZONTAL", dmgMult = 0.95, telegraph = { "grid", "audio" }, element = "none" },
                },
            },
            {
                id         = "s4_echo_triplet3",
                name       = "공명 3박자 연타",
                targetRule = "random",
                warnLeadMs = 550,
                hits = {
                    { timeMs = 760,  cells = "SINGLE",     dmgMult = 0.60, telegraph = { "grid", "audio" }, element = "none" },
                    { timeMs = 1280, cells = "HORIZONTAL", dmgMult = 0.75, telegraph = { "grid", "audio" }, element = "none" },
                    { timeMs = 1820, cells = "ALL_CELLS",  dmgMult = 0.90, telegraph = { "grid", "audio" }, element = "none" },
                },
            },
        },
    },

    s5_mob_blade = {
        id            = "s5_mob_blade",
        name          = "갑각 메시병",
        stage         = 5,
        kind          = "mob",
        maxHp         = 205,
        atk           = 22,
        spd           = 11,
        scale         = 1.05,
        isBoss        = false,
        patternSelect = "cycle",
        introMsg      = "단단한 갑각 모델로 실체화된 갑각 메시병이 전투 태세를 취한다!",
        patterns = {
            {
                id         = "s5_blade_cleave2",
                name       = "가로세로 베기",
                targetRule = "random",
                warnLeadMs = 560,
                hits = {
                    { timeMs = 800,  cells = "HORIZONTAL", dmgMult = 0.85, telegraph = { "grid", "weapon" }, element = "none" },
                    { timeMs = 1380, cells = "VERTICAL",   dmgMult = 1.00, telegraph = { "grid", "weapon" }, element = "none" },
                },
            },
            {
                id         = "s5_blade_heavy2",
                name       = "중량 내려치기",
                targetRule = "lowest_hp",
                warnLeadMs = 550,
                hits = {
                    { timeMs = 820,  cells = "VERTICAL",  dmgMult = 0.85, telegraph = { "grid", "weapon", "audio" }, element = "none" },
                    { timeMs = 1440, cells = "ALL_CELLS", dmgMult = 1.05, telegraph = { "grid", "weapon", "audio" }, element = "none" },
                },
            },
        },
    },

    s6_mob_feint = {
        id            = "s6_mob_feint",
        name          = "인형 기습병",
        stage         = 6,
        kind          = "mob",
        maxHp         = 225,
        atk           = 24,
        spd           = 12,
        scale         = 1.05,
        isBoss        = false,
        patternSelect = "cycle",
        introMsg      = "속임수 예비동작을 섞어대는 인형 기습병이 튀어나왔다!",
        patterns = {
            {
                id         = "s6_feint_rush2",
                name       = "페인트 2연격",
                targetRule = "random",
                warnLeadMs = 560,
                hits = {
                    { timeMs = 820,  cells = "VERTICAL",   dmgMult = 0.80, telegraph = { "grid", "feint" }, element = "none" },
                    { timeMs = 1400, cells = "HORIZONTAL", dmgMult = 0.95, telegraph = { "grid", "audio" }, element = "none" },
                },
            },
            {
                id         = "s6_feint_flurry3",
                name       = "속임수 난무 3연타",
                targetRule = "random",
                warnLeadMs = 540,
                hits = {
                    { timeMs = 760,  cells = "SINGLE",     dmgMult = 0.65, telegraph = { "grid", "feint" }, element = "none" },
                    { timeMs = 1280, cells = "HORIZONTAL", dmgMult = 0.75, telegraph = { "grid", "feint" }, element = "none" },
                    { timeMs = 1820, cells = "ALL_CELLS",  dmgMult = 0.90, telegraph = { "grid", "audio" }, element = "none" },
                },
            },
        },
    },

    s7_mob_glare = {
        id            = "s7_mob_glare",
        name          = "섬광 파수병",
        stage         = 7,
        kind          = "mob",
        maxHp         = 250,
        atk           = 26,
        spd           = 12,
        scale         = 1.10,
        isBoss        = false,
        patternSelect = "cycle",
        introMsg      = "눈부신 빛을 뿜으며 섬광 파수병이 시야를 가린다!",
        patterns = {
            {
                id         = "s7_glare_flash2",
                name       = "눈부심 2연타",
                targetRule = "random",
                warnLeadMs = 550,
                hits = {
                    { timeMs = 800,  cells = "HORIZONTAL", dmgMult = 0.85, telegraph = { "grid", "flash" }, element = "none" },
                    { timeMs = 1360, cells = "VERTICAL",   dmgMult = 0.95, telegraph = { "grid", "flash" }, element = "none" },
                },
            },
            {
                id         = "s7_glare_burst3",
                name       = "섬광 교차 3연격",
                targetRule = "lowest_hp",
                warnLeadMs = 540,
                hits = {
                    { timeMs = 760,  cells = "VERTICAL",   dmgMult = 0.65, telegraph = { "grid", "flash" }, element = "none" },
                    { timeMs = 1280, cells = "HORIZONTAL", dmgMult = 0.75, telegraph = { "grid", "feint" }, element = "none" },
                    { timeMs = 1820, cells = "ALL_CELLS",  dmgMult = 0.95, telegraph = { "grid", "flash" }, element = "none" },
                },
            },
        },
    },

    s8_mob_drop = {
        id            = "s8_mob_drop",
        name          = "그림자 낙하병",
        stage         = 8,
        kind          = "mob",
        maxHp         = 275,
        atk           = 28,
        spd           = 13,
        scale         = 1.10,
        isBoss        = false,
        patternSelect = "cycle",
        introMsg      = "바닥 그림자가 커지며 그림자 낙하병이 공중에서 덮쳐온다!",
        patterns = {
            {
                id         = "s8_drop_dive2",
                name       = "공중 낙하 2연격",
                targetRule = "random",
                warnLeadMs = 560,
                hits = {
                    { timeMs = 840,  cells = "VERTICAL",   dmgMult = 0.90, telegraph = { "grid", "shadow" }, element = "none" },
                    { timeMs = 1440, cells = "HORIZONTAL", dmgMult = 0.95, telegraph = { "grid", "audio" },  element = "none" },
                },
            },
            {
                id         = "s8_drop_ambush3",
                name       = "그림자 급습 3연타",
                targetRule = "random",
                warnLeadMs = 540,
                hits = {
                    { timeMs = 800,  cells = "SINGLE",    dmgMult = 0.70, telegraph = { "grid", "shadow" }, element = "none" },
                    { timeMs = 1340, cells = "VERTICAL",  dmgMult = 0.75, telegraph = { "grid", "shadow" }, element = "none" },
                    { timeMs = 1900, cells = "ALL_CELLS", dmgMult = 0.95, telegraph = { "grid", "flash" },  element = "none" },
                },
            },
        },
    },

    s9_mob_elem = {
        id            = "s9_mob_elem",
        name          = "원소 파편병",
        stage         = 9,
        kind          = "mob",
        maxHp         = 300,
        atk           = 30,
        spd           = 14,
        scale         = 1.15,
        isBoss        = false,
        patternSelect = "cycle",
        introMsg      = "불꽃과 전기를 두른 원소 파편병이 격렬하게 진동한다!",
        patterns = {
            {
                id         = "s9_elem_dual2",
                name       = "화염-전격 2연타",
                targetRule = "random",
                warnLeadMs = 550,
                hits = {
                    { timeMs = 800,  cells = "HORIZONTAL", dmgMult = 0.85, telegraph = { "grid", "particle" }, element = "fire" },
                    { timeMs = 1380, cells = "ALL_CELLS",  dmgMult = 0.95, telegraph = { "grid", "audio" },    element = "electric" },
                },
            },
            {
                id         = "s9_elem_tri3",
                name       = "원소 폭주 3연격",
                targetRule = "lowest_hp",
                warnLeadMs = 540,
                hits = {
                    { timeMs = 760,  cells = "VERTICAL",   dmgMult = 0.70, telegraph = { "grid", "particle" }, element = "fire" },
                    { timeMs = 1280, cells = "SINGLE",     dmgMult = 0.75, telegraph = { "grid", "audio" },    element = "electric" },
                    { timeMs = 1840, cells = "HORIZONTAL", dmgMult = 0.95, telegraph = { "grid", "shadow" },   element = "fire" },
                },
            },
        },
    },

    -- ========================================================================
    -- 스테이지 1~9 기능 보스 (9종) — 각 보스는 기능 N을 예외 보유하며 격파 시 해금
    -- ========================================================================
    s1_boss_texture = {
        id            = "s1_boss_texture",
        name          = "텍스처 수호자",
        stage         = 1,
        kind          = "boss",
        maxHp         = 450,
        atk           = 30,
        spd           = 10,
        scale         = 1.35,
        isBoss        = true,
        unlockFeature = "texture",
        bossException = "texture",
        patternSelect = "cycle",
        introMsg      = "무채색 세계에서 홀로 텍스처를 두른 '텍스처 수호자'가 나타났다!",
        patterns = {
            {
                id         = "s1_boss_stripe2",
                name       = "줄무늬 세로 강타",
                targetRule = "random",
                warnLeadMs = 620,
                hits = {
                    { timeMs = 860,  cells = "VERTICAL", dmgMult = 0.85, telegraph = { "grid", "pattern" }, element = "none" },
                    { timeMs = 1520, cells = "SINGLE",   dmgMult = 0.95, telegraph = { "grid", "pattern" }, element = "none" },
                },
            },
            {
                id         = "s1_boss_stamp2",
                name       = "텍스처 각인 2연타",
                targetRule = "random",
                warnLeadMs = 600,
                hits = {
                    { timeMs = 840,  cells = "VERTICAL",  dmgMult = 0.80, telegraph = { "grid", "pattern" }, element = "none" },
                    { timeMs = 1540, cells = "ALL_CELLS", dmgMult = 1.05, telegraph = { "grid", "pattern" }, element = "none" },
                },
            },
        },
    },

    s2_boss_3d = {
        id            = "s2_boss_3d",
        name          = "3D 큐브 수호자",
        stage         = 2,
        kind          = "boss",
        maxHp         = 490,
        atk           = 32,
        spd           = 10,
        scale         = 1.40,
        isBoss        = true,
        unlockFeature = "3d",
        bossException = "3d",
        patternSelect = "cycle",
        introMsg      = "2D 평면 위에서 홀로 입체 회전하는 '3D 큐브 수호자'가 강림했다!",
        patterns = {
            {
                -- 2D 구간에서는 W/S 회피가 잠겨 있으므로 수평 2연타가 쳐내기(E)를 유도한다
                id         = "s2_boss_horiz2",
                name       = "입체 수평 2연 베기",
                targetRule = "random",
                warnLeadMs = 620,
                hits = {
                    { timeMs = 860,  cells = "HORIZONTAL", dmgMult = 0.85, telegraph = { "grid", "pattern" }, element = "none" },
                    { timeMs = 1540, cells = "HORIZONTAL", dmgMult = 1.00, telegraph = { "grid", "pattern" }, element = "none" },
                },
            },
            {
                id         = "s2_boss_cube3",
                name       = "큐브 삼연격",
                targetRule = "random",
                warnLeadMs = 600,
                hits = {
                    { timeMs = 820,  cells = "VERTICAL",   dmgMult = 0.70, telegraph = { "grid", "pattern" }, element = "none" },
                    { timeMs = 1420, cells = "HORIZONTAL", dmgMult = 0.85, telegraph = { "grid", "pattern" }, element = "none" },
                    { timeMs = 2040, cells = "ALL_CELLS",  dmgMult = 1.05, telegraph = { "grid", "pattern" }, element = "none" },
                },
            },
        },
    },

    s3_boss_audio = {
        id            = "s3_boss_audio",
        name          = "공명의 수호자",
        stage         = 3,
        kind          = "boss",
        maxHp         = 530,
        atk           = 34,
        spd           = 11,
        scale         = 1.45,
        isBoss        = true,
        unlockFeature = "audio",
        bossException = "audio",
        patternSelect = "cycle",
        introMsg      = "침묵의 세계에 홀로 파동을 울리는 '공명의 수호자'가 나타났다!",
        patterns = {
            {
                id         = "s3_boss_pulse2",
                name       = "공명 파동 2연타",
                targetRule = "random",
                warnLeadMs = 580,
                hits = {
                    { timeMs = 820,  cells = "HORIZONTAL", dmgMult = 0.85, telegraph = { "grid", "audio" }, element = "none" },
                    { timeMs = 1420, cells = "VERTICAL",   dmgMult = 0.95, telegraph = { "grid", "audio" }, element = "none" },
                },
            },
            {
                id         = "s3_boss_crescendo3",
                name       = "크레센도 3박자",
                targetRule = "random",
                warnLeadMs = 560,
                hits = {
                    { timeMs = 780,  cells = "SINGLE",     dmgMult = 0.65, telegraph = { "grid", "audio" }, element = "none" },
                    { timeMs = 1320, cells = "HORIZONTAL", dmgMult = 0.80, telegraph = { "grid", "audio" }, element = "none" },
                    { timeMs = 1880, cells = "ALL_CELLS",  dmgMult = 1.05, telegraph = { "grid", "audio" }, element = "none" },
                },
            },
        },
    },

    s4_boss_mesh = {
        id            = "s4_boss_mesh",
        name          = "메시 집행자",
        stage         = 4,
        kind          = "boss",
        maxHp         = 575,
        atk           = 36,
        spd           = 11,
        scale         = 1.50,
        isBoss        = true,
        unlockFeature = "static_mesh",
        bossException = "static_mesh",
        patternSelect = "cycle",
        introMsg      = "도형들 사이에서 온전한 3D 모델을 갖춘 '메시 집행자'가 앞을 막아선다!",
        patterns = {
            {
                id         = "s4_boss_cleave2",
                name       = "집행자 대검 베기",
                targetRule = "random",
                warnLeadMs = 580,
                hits = {
                    { timeMs = 820,  cells = "HORIZONTAL", dmgMult = 0.90, telegraph = { "grid", "weapon", "audio" }, element = "none" },
                    { timeMs = 1440, cells = "VERTICAL",   dmgMult = 1.00, telegraph = { "grid", "weapon", "audio" }, element = "none" },
                },
            },
            {
                id         = "s4_boss_exec3",
                name       = "집행 3연참",
                targetRule = "lowest_hp",
                warnLeadMs = 560,
                hits = {
                    { timeMs = 780,  cells = "VERTICAL",   dmgMult = 0.70, telegraph = { "grid", "weapon" },          element = "none" },
                    { timeMs = 1340, cells = "HORIZONTAL", dmgMult = 0.80, telegraph = { "grid", "weapon" },          element = "none" },
                    { timeMs = 1920, cells = "ALL_CELLS",  dmgMult = 1.05, telegraph = { "grid", "weapon", "audio" }, element = "none" },
                },
            },
        },
    },

    s5_boss_anim = {
        id            = "s5_boss_anim",
        name          = "움직이는 인형사",
        stage         = 5,
        kind          = "boss",
        maxHp         = 620,
        atk           = 38,
        spd           = 12,
        scale         = 1.50,
        isBoss        = true,
        unlockFeature = "anim",
        bossException = "anim",
        patternSelect = "cycle",
        introMsg      = "정지한 세상에서 홀로 생동감 있게 움직이는 '움직이는 인형사'가 나타났다!",
        patterns = {
            {
                id         = "s5_boss_basic1",
                name       = "정의의 일격",
                targetRule = "random",
                warnLeadMs = 580,
                animAction = "Attack",
                hits = {
                    { timeMs = 840, cells = "VERTICAL", dmgMult = 1.00, telegraph = { "grid", "feint" }, element = "none" },
                },
            },
            {
                id         = "s5_boss_skill1",
                name       = "충격파 강타 (강공격)",
                targetRule = "random",
                warnLeadMs = 600,
                windowMult = 0.72,
                animAction = "Skill",
                animLeadMs = 400,
                hits = {
                    { timeMs = 900, cells = "HORIZONTAL", dmgMult = 1.45, telegraph = { "grid", "audio" }, element = "none" },
                },
            },
        },
    },

    s6_boss_light = {
        id            = "s6_boss_light",
        name          = "눈부신 광원",
        stage         = 6,
        kind          = "boss",
        maxHp         = 665,
        atk           = 40,
        spd           = 12,
        scale         = 1.55,
        isBoss        = true,
        unlockFeature = "light",
        bossException = "light",
        patternSelect = "weighted",   -- 비율로 뽑고, signature(가장 센 기술)는 최소 3턴마다 한 번
        signatureEvery = 3,
        introMsg      = "강렬한 조명과 요철을 뿜어내는 '눈부신 광원'이 전장을 비춘다!",
        patterns = {
            {
                id         = "s6_boss_basic1",
                weight     = 70,
                name       = "전기톱 베기",
                targetRule = "random",
                warnLeadMs = 580,
                animAction = "Attack",
                hits = {
                    { timeMs = 840, cells = "VERTICAL", dmgMult = 1.00, telegraph = { "grid", "flash" }, element = "none" },
                },
            },
            {
                id         = "s6_boss_strong1",
                weight     = 30,
                signature  = true,   -- 가장 센 기술
                name       = "광원 강절단 (강공격)",
                targetRule = "random",
                warnLeadMs = 600,
                windowMult = 0.72,
                animAction = "Skill",
                animLeadMs = 420,
                hits = {
                    { timeMs = 920, cells = "HORIZONTAL", dmgMult = 1.50, telegraph = { "grid", "flash", "audio" }, element = "none" },
                },
            },
        },
    },

    s7_boss_shadow = {
        id            = "s7_boss_shadow",
        name          = "그림자 군주",
        stage         = 7,
        kind          = "boss",
        maxHp         = 710,
        atk           = 42,
        spd           = 13,
        scale         = 1.55,
        isBoss        = true,
        unlockFeature = "shadow",
        bossException = "shadow",
        patternSelect = "weighted",   -- 비율로 뽑고, signature(가장 센 기술)는 최소 3턴마다 한 번
        signatureEvery = 3,
        introMsg      = "짙은 그림자를 드리우며 '그림자 군주'가 공중으로 솟구친다!",
        patterns = {
            {
                id         = "s7_boss_basic1",
                weight     = 60,
                name       = "그림자 할퀴기",
                targetRule = "random",
                warnLeadMs = 580,
                animAction = "Attack",
                hits = {
                    { timeMs = 840, cells = "VERTICAL", dmgMult = 1.00, telegraph = { "grid", "feint" }, element = "none" },
                },
            },
            {
                id         = "s7_boss_jump1",
                weight     = 20,
                name       = "암영 도약 강타 (강공격)",
                targetRule = "lowest_hp",
                warnLeadMs = 600,
                windowMult = 0.72,
                animAction = "Skill",
                animLeadMs = 420,
                hits = {
                    { timeMs = 920, cells = "ALL_CELLS", dmgMult = 1.50, telegraph = { "grid", "shadow", "audio" }, element = "none" },
                },
            },
            {
                id         = "s7_boss_combo2",
                weight     = 20,
                signature  = true,   -- 가장 센 기술
                name       = "그림자 2연속 할퀴기",
                targetRule = "random",
                warnLeadMs = 580,
                animAction = "Attack",
                hits = {
                    { timeMs = 820,  cells = "VERTICAL",   dmgMult = 0.85, telegraph = { "grid", "feint" }, element = "none" },
                    { timeMs = 1420, cells = "HORIZONTAL", dmgMult = 0.95, telegraph = { "grid", "audio" }, element = "none" },
                },
            },
        },
    },

    s8_boss_particle = {
        id            = "s8_boss_particle",
        name          = "원소 폭풍",
        stage         = 8,
        kind          = "boss",
        maxHp         = 755,
        atk           = 44,
        spd           = 13,
        scale         = 1.60,
        isBoss        = true,
        unlockFeature = "particle",
        bossException = "particle",
        patternSelect = "weighted",   -- 비율로 뽑고, signature(가장 센 기술)는 최소 3턴마다 한 번
        signatureEvery = 3,
        introMsg      = "화염과 전격 파티클을 휘감은 '원소 폭풍'이 몰아친다!",
        patterns = {
            {
                id         = "s8_boss_basic1",
                weight     = 60,
                name       = "원소 일격",
                targetRule = "random",
                warnLeadMs = 580,
                animAction = "Attack",
                hits = {
                    { timeMs = 840, cells = "HORIZONTAL", dmgMult = 1.00, telegraph = { "grid", "particle" }, element = "fire" },
                },
            },
            {
                id         = "s8_boss_strong1",
                weight     = 15,
                name       = "과부하 일격 (강공격)",
                targetRule = "lowest_hp",
                warnLeadMs = 600,
                windowMult = 0.70,
                animAction = "Skill",
                animLeadMs = 400,
                hits = {
                    { timeMs = 920, cells = "ALL_CELLS", dmgMult = 1.55, telegraph = { "grid", "flash", "audio" }, element = "electric" },
                },
            },
            {
                id         = "s8_boss_combo3",
                weight     = 25,
                signature  = true,   -- 가장 센 기술
                name       = "원소 폭풍 3연타",
                targetRule = "random",
                warnLeadMs = 560,
                hits = {
                    { timeMs = 800,  cells = "HORIZONTAL", dmgMult = 0.72, telegraph = { "grid", "particle" }, element = "fire",     anim = "Attack" },
                    { timeMs = 1360, cells = "VERTICAL",   dmgMult = 0.80, telegraph = { "grid", "particle" }, element = "fire",     anim = "Attack2" },
                    { timeMs = 1940, cells = "ALL_CELLS",  dmgMult = 1.00, telegraph = { "grid", "audio" },    element = "electric", anim = "Attack3" },
                },
            },
        },
    },

    s9_boss_terrain = {
        id            = "s9_boss_terrain",
        name          = "대지의 조율자",
        stage         = 9,
        kind          = "boss",
        maxHp         = 800,
        atk           = 45,
        spd           = 14,
        scale         = 1.65,
        isBoss        = true,
        unlockFeature = "terrain",
        bossException = "terrain",
        patternSelect = "weighted",   -- 비율로 뽑고, signature(가장 센 기술)는 최소 3턴마다 한 번
        signatureEvery = 3,
        introMsg      = "날개를 펼친 고대 용 '대지의 조율자'가 포효하며 전장을 뒤흔든다!",
        patterns = {
            {
                id         = "s9_boss_basic1",
                weight     = 50,
                name       = "용발톱 할퀴기",
                targetRule = "random",
                warnLeadMs = 580,
                animAction = "Attack",
                hits = {
                    { timeMs = 840, cells = "VERTICAL", dmgMult = 1.00, telegraph = { "grid", "shadow" }, element = "none" },
                },
            },
            {
                id         = "s9_boss_strong1",
                weight     = 10,
                name       = "대지 붕괴 일격 (강공격)",
                targetRule = "lowest_hp",
                warnLeadMs = 600,
                windowMult = 0.70,
                animAction = "Skill",
                animLeadMs = 420,
                hits = {
                    { timeMs = 920, cells = "ALL_CELLS", dmgMult = 1.55, telegraph = { "grid", "shadow", "audio" }, element = "none" },
                },
            },
            {
                id         = "s9_boss_combo3",
                weight     = 20,
                name       = "융기 파쇄 3연격",
                targetRule = "random",
                warnLeadMs = 560,
                hits = {
                    { timeMs = 800,  cells = "VERTICAL",   dmgMult = 0.72, telegraph = { "grid", "shadow" }, element = "none",     anim = "Attack" },
                    { timeMs = 1360, cells = "HORIZONTAL", dmgMult = 0.82, telegraph = { "grid", "feint" },  element = "fire",     anim = "Attack2" },
                    { timeMs = 1940, cells = "ALL_CELLS",  dmgMult = 1.00, telegraph = { "grid", "audio" },  element = "electric", anim = "Attack3" },
                },
            },
            {
                id         = "s9_boss_breath",
                weight     = 20,
                signature  = true,   -- 가장 센 기술
                name       = "드래곤 브레스 (순차 전체)",
                targetRule = "seq_allies",
                warnLeadMs = 600,
                animAction = "Skill",
                animLeadMs = 700,
                seqBaseMs  = 1020,
                seqStepMs  = 680,
                vfx        = "dragon_breath",
                hits = {
                    { timeMs = 1020, cells = "HORIZONTAL", dmgMult = 1.05, telegraph = { "grid", "particle", "audio" }, element = "none", vfx = "dragon_breath" },
                },
            },
        },
    },

    -- ========================================================================
    -- 최종 보스 (1종) — 수료 심사 (광역 바닥 폭발 + 4연타 + 순차/광역 파티클)
    -- ========================================================================
    final_boss_grad = {
        id            = "final_boss_grad",
        name          = "수료 심사",
        stage         = 10,
        kind          = "final_boss",
        maxHp         = 1200,
        atk           = 48,
        spd           = 12,
        scale         = 1.75,
        isBoss        = true,
        patternSelect = "weighted",   -- 비율로 뽑고, signature(가장 센 기술)는 최소 3턴마다 한 번
        signatureEvery = 3,
        introMsg      = "모든 엔진 진화를 시험하는 마지막 관문, 최종 보스 '수료 심사'가 시작된다!",
        patterns = {
            {
                -- 기본 공격: 바닥에서 붉은 이펙트가 퉁-퉁-퉁 전진하며 터지는 전체 일괄 방어 공격
                id         = "final_basic_aoe",
                weight     = 40,
                name       = "심연의 지면 파열 (전체 일괄)",
                targetRule = "all_allies",
                warnLeadMs = 760,
                animAction = "Attack",
                animLeadMs = 360,
                vfx        = "final_crimson_aoe",
                hits = {
                    { timeMs = 1040, cells = "HORIZONTAL", dmgMult = 1.05, telegraph = { "grid", "particle", "audio" }, element = "none", vfx = "final_crimson_aoe" },
                },
            },
            {
                id         = "final_strong1",
                weight     = 10,
                name       = "심판의 뇌격 (강공격)",
                targetRule = "lowest_hp",
                warnLeadMs = 620,
                windowMult = 0.68,
                animAction = "Skill",
                animLeadMs = 380,
                vfx        = "final_electric_step",
                hits = {
                    { timeMs = 940, cells = "ALL_CELLS", dmgMult = 1.55, telegraph = { "grid", "flash", "audio" }, element = "electric", vfx = "final_electric_step" },
                },
            },
            {
                id         = "final_combo4",
                weight     = 25,
                name       = "최종 관문 4연격",
                targetRule = "random",
                warnLeadMs = 560,
                animAction = "Attack",
                vfx        = "final_electric_step",
                hits = {
                    { timeMs = 820,  cells = "VERTICAL",   dmgMult = 0.65, telegraph = { "grid", "particle" }, element = "none",     vfx = "final_electric_step" },
                    { timeMs = 1360, cells = "HORIZONTAL", dmgMult = 0.72, telegraph = { "grid", "particle" }, element = "fire",     vfx = "final_electric_step" },
                    { timeMs = 1900, cells = "VERTICAL",   dmgMult = 0.80, telegraph = { "grid", "flash" },    element = "none",     vfx = "final_electric_step" },
                    { timeMs = 2460, cells = "ALL_CELLS",  dmgMult = 1.00, telegraph = { "grid", "audio" },    element = "electric", vfx = "final_electric_step" },
                },
            },
            {
                id         = "final_aoe_burst",
                weight     = 25,
                signature  = true,   -- 가장 센 기술 (파티 전체 합계 데미지가 가장 크다)
                name       = "수료 심사 광역 방출 (전체 일괄)",
                targetRule = "all_allies",
                warnLeadMs = 640,
                animAction = "Skill",
                animLeadMs = 380,
                vfx        = "final_aoe_burst",
                hits = {
                    { timeMs = 960,  cells = "HORIZONTAL", dmgMult = 0.80, telegraph = { "grid", "particle" },       element = "none",     vfx = "final_aoe_burst" },
                    { timeMs = 1660, cells = "ALL_CELLS",  dmgMult = 1.05, telegraph = { "grid", "audio", "flash" }, element = "electric", vfx = "final_aoe_burst" },
                },
            },
        },
    },
}

-- ============================================================================
-- 조우 테이블 (ENCOUNTER_DB)
--   - 스테이지 1~9 잡몹/보스 + 최종 보스 정규 조우
--   - tutorialId는 jrpg_text.lua TUTORIAL_LINES 키와 일치 (최초 1회 표시)
--   - JRPG_Prototype.scene 호환용 별칭(tutorial/goblin/knight/boss)은 STAGE-02 전환 전까지 유지
-- ============================================================================
local ENCOUNTER_DB = {
    -- Stage 1 (무채색 / 2D)
    s1_mob_1 = {
        id         = "s1_mob_1",
        stage      = 1,
        isBoss     = false,
        enemies    = { "s1_mob_wire" },
        tutorialId = "attack",
        introMsg   = "와이어프레임 병정이 나타났다! 타이밍 바에 맞춰 공격하자!",
    },
    s1_mob_2 = {
        id         = "s1_mob_2",
        stage      = 1,
        isBoss     = false,
        enemies    = { "s1_mob_wire", "s1_mob_wire" },
        tutorialId = "dodge_lr",
        introMsg   = "와이어프레임 병정 둘이 협공한다! 빨간 칸을 보고 [A/D]로 회피하자!",
    },
    s1_boss = {
        id         = "s1_boss",
        stage      = 1,
        isBoss     = true,
        enemies    = { "s1_boss_texture" },
        tutorialId = "parry",
        introMsg   = "1스테이지 보스 '텍스처 수호자' 출현! 전체 공격은 [E] 쳐내기로 막자!",
    },

    -- Stage 2 (텍스처 / 2D)
    s2_mob_1 = {
        id         = "s2_mob_1",
        stage      = 2,
        isBoss     = false,
        enemies    = { "s2_mob_stripe", "s1_mob_wire" },
        tutorialId = "swap",
        introMsg   = "줄무늬 정찰병 부대가 나타났다! [5/Q]로 대기 동료와 교체할 수 있다!",
    },
    s2_mob_2 = {
        id         = "s2_mob_2",
        stage      = 2,
        isBoss     = false,
        enemies    = { "s2_mob_stripe", "s2_mob_stripe" },
        introMsg   = "줄무늬 정찰병 둘이 무늬를 번뜩이며 돌진한다!",
    },
    s2_boss = {
        id         = "s2_boss",
        stage      = 2,
        isBoss     = true,
        enemies    = { "s2_boss_3d" },
        tutorialId = "parry",
        introMsg   = "2스테이지 보스 '3D 큐브 수호자' 출현! 2D 구간 수평 베기는 [E] 쳐내기로 받아내자!",
    },

    -- Stage 3 (3D)
    s3_mob_1 = {
        id         = "s3_mob_1",
        stage      = 3,
        isBoss     = false,
        enemies    = { "s3_mob_hopper", "s2_mob_stripe" },
        tutorialId = "dodge_3d",
        introMsg   = "입체 도약병이 나타났다! 수평 베기는 [W] 점프나 [S] 숙이기로 회피하자!",
    },
    s3_mob_2 = {
        id         = "s3_mob_2",
        stage      = 3,
        isBoss     = false,
        enemies    = { "s3_mob_hopper", "s3_mob_hopper" },
        introMsg   = "입체 도약병 둘이 상하좌우로 몰아친다!",
    },
    s3_boss = {
        id         = "s3_boss",
        stage      = 3,
        isBoss     = true,
        enemies    = { "s3_boss_audio" },
        introMsg   = "3스테이지 보스 '공명의 수호자' 출현! 침묵을 깨는 파동에 집중하자!",
    },

    -- Stage 4 (오디오)
    s4_mob_1 = {
        id         = "s4_mob_1",
        stage      = 4,
        isBoss     = false,
        enemies    = { "s4_mob_echo", "s3_mob_hopper" },
        tutorialId = "audio_cue",
        introMsg   = "공명 척후병이 예고음을 울린다! 소리에 맞춰 회피·쳐내기하자!",
    },
    s4_mob_2 = {
        id         = "s4_mob_2",
        stage      = 4,
        isBoss     = false,
        enemies    = { "s4_mob_echo", "s4_mob_echo" },
        introMsg   = "공명 척후병 둘이 박자를 맞춰 협공한다!",
    },
    s4_boss = {
        id         = "s4_boss",
        stage      = 4,
        isBoss     = true,
        enemies    = { "s4_boss_mesh" },
        introMsg   = "4스테이지 보스 '메시 집행자' 출현! 거대한 실체 모델이 압박해온다!",
    },

    -- Stage 5 (스태틱 메시)
    s5_mob_1 = {
        id         = "s5_mob_1",
        stage      = 5,
        isBoss     = false,
        enemies    = { "s5_mob_blade", "s4_mob_echo" },
        introMsg   = "갑각 메시병과 공명 척후병이 진형을 갖추고 달려든다!",
    },
    s5_mob_2 = {
        id         = "s5_mob_2",
        stage      = 5,
        isBoss     = false,
        enemies    = { "s5_mob_blade", "s5_mob_blade", "s3_mob_hopper" },
        introMsg   = "갑각 메시병 무리가 전선을 압박한다!",
    },
    s5_boss = {
        id         = "s5_boss",
        stage      = 5,
        isBoss     = true,
        enemies    = { "s5_boss_anim" },
        introMsg   = "5스테이지 보스 '움직이는 인형사' 출현! 속임수 예비동작에 속지 말자!",
    },

    -- Stage 6 (스켈레탈 + 애니메이션)
    s6_mob_1 = {
        id         = "s6_mob_1",
        stage      = 6,
        isBoss     = false,
        enemies    = { "s6_mob_feint", "s5_mob_blade" },
        introMsg   = "인형 기습병이 페인트 동작으로 교란을 시도한다!",
    },
    s6_mob_2 = {
        id         = "s6_mob_2",
        stage      = 6,
        isBoss     = false,
        enemies    = { "s6_mob_feint", "s6_mob_feint" },
        introMsg   = "인형 기습병 둘이 엇박자로 파고든다!",
    },
    s6_boss = {
        id         = "s6_boss",
        stage      = 6,
        isBoss     = true,
        enemies    = { "s6_boss_light" },
        introMsg   = "6스테이지 보스 '눈부신 광원' 출현! 번쩍이는 섬광 직후를 노려 막아내자!",
    },

    -- Stage 7 (빛 + 노멀 맵)
    s7_mob_1 = {
        id         = "s7_mob_1",
        stage      = 7,
        isBoss     = false,
        enemies    = { "s7_mob_glare", "s6_mob_feint" },
        introMsg   = "섬광 파수병이 시야를 흔들며 덮쳐온다!",
    },
    s7_mob_2 = {
        id         = "s7_mob_2",
        stage      = 7,
        isBoss     = false,
        enemies    = { "s7_mob_glare", "s7_mob_glare", "s5_mob_blade" },
        introMsg   = "섬광 파수병 편대가 전장을 환하게 밝히며 돌격한다!",
    },
    s7_boss = {
        id         = "s7_boss",
        stage      = 7,
        isBoss     = true,
        enemies    = { "s7_boss_shadow" },
        introMsg   = "7스테이지 보스 '그림자 군주' 출현! 공중 낙하 그림자를 주시하자!",
    },

    -- Stage 8 (그림자)
    s8_mob_1 = {
        id         = "s8_mob_1",
        stage      = 8,
        isBoss     = false,
        enemies    = { "s8_mob_drop", "s7_mob_glare" },
        tutorialId = "shadow_cue",
        introMsg   = "그림자 낙하병이 뛰어올랐다! 바닥 그림자가 커지는 순간에 맞춰 막자!",
    },
    s8_mob_2 = {
        id         = "s8_mob_2",
        stage      = 8,
        isBoss     = false,
        enemies    = { "s8_mob_drop", "s8_mob_drop" },
        introMsg   = "그림자 낙하병 둘이 연달아 공중 강하를 준비한다!",
    },
    s8_boss = {
        id         = "s8_boss",
        stage      = 8,
        isBoss     = true,
        enemies    = { "s8_boss_particle" },
        tutorialId = "element",
        introMsg   = "8스테이지 보스 '원소 폭풍' 출현! 불은 회피, 전기는 쳐내기로 막아내자!",
    },

    -- Stage 9 (파티클)
    s9_mob_1 = {
        id         = "s9_mob_1",
        stage      = 9,
        isBoss     = false,
        enemies    = { "s9_mob_elem", "s8_mob_drop" },
        tutorialId = "element",
        introMsg   = "원소 파편병이 화염과 전격을 번갈아 퍼붓는다!",
    },
    s9_mob_2 = {
        id         = "s9_mob_2",
        stage      = 9,
        isBoss     = false,
        enemies    = { "s9_mob_elem", "s9_mob_elem", "s7_mob_glare" },
        introMsg   = "최후의 수비대 원소 파편병 편대가 길을 막아섰다!",
    },
    s9_boss = {
        id         = "s9_boss",
        stage      = 9,
        isBoss     = true,
        enemies    = { "s9_boss_terrain" },
        introMsg   = "9스테이지 보스 '대지의 조율자' 출현! 모든 진화 기믹을 총동원해 돌파하자!",
    },

    -- Final Stage (지형 해금 후 최종 무대)
    final_boss = {
        id         = "final_boss",
        stage      = 10,
        isBoss     = true,
        enemies    = { "final_boss_grad" },
        introMsg   = "최종 보스 '수료 심사' 강림! 정글 4기 7팀의 모든 역량을 증명하자!",
    },

    -- ------------------------------------------------------------------------
    -- JRPG_Prototype.scene 호환 별칭 (STAGE-02 씬 전환 완료 전까지 메인 루프 유지용)
    -- ------------------------------------------------------------------------
    tutorial = {
        id         = "tutorial",
        stage      = 1,
        isBoss     = false,
        enemies    = { "s1_mob_wire" },
        tutorialId = "attack",
        introMsg   = "훈련용 와이어프레임 병정이 나타났다! 공격·회피·쳐내기 기본을 익혀보자!",
    },
    goblin = {
        id         = "goblin",
        stage      = 1,
        isBoss     = false,
        actorName  = "Enemy_Goblin",
        enemies    = { "s1_mob_wire", "s1_mob_wire" },
        tutorialId = "dodge_lr",
        introMsg   = "와이어프레임 병정 둘이 앞을 막아섰다!",
    },
    knight = {
        id         = "knight",
        stage      = 2,
        isBoss     = false,
        actorName  = "Enemy_Knight",
        enemies    = { "s2_mob_stripe", "s1_mob_wire" },
        tutorialId = "swap",
        introMsg   = "줄무늬 정찰병과 호위 병정이 진형을 갖췄다!",
    },
    boss = {
        id         = "boss",
        stage      = 10,
        isBoss     = true,
        actorName  = "Enemy_Boss",
        -- 프로토타입 루프의 마지막 전투: 최종 보스를 이기면 엔딩으로 이어진다
        enemies    = { "final_boss_grad" },
        tutorialId = "parry",
        introMsg   = "최종 보스 '수료 심사' 강림! 전체 공격은 [E] 쳐내기로 막아내자!",
    },
}

-- 필드 액터 이름이 없는 조우는 "Enc_<조우 id>" (정글 캠퍼스에 에디터로 배치, STAGE-09).
-- 씬에 그 이름의 액터가 없으면 아무 일도 없다 (전투·필드·적 겉모습 모듈 모두 없는 액터를 건너뛴다)
for id, enc in pairs(ENCOUNTER_DB) do
    if enc.actorName == nil then enc.actorName = "Enc_" .. id end
end

return {
    ENEMY_DB     = ENEMY_DB,
    ENCOUNTER_DB = ENCOUNTER_DB,
}

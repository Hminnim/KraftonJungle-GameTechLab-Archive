-- 대사, 스태프롤, 튜토리얼·진화·동료 합류 안내 문구 (소유: D)
-- jrpg_main.lua, jrpg_ui.lua, jrpg_field.lua, jrpg_evolution.lua가 사용한다.

local TEAM_CREDITS = {
    cohort = "KRAFTON JUNGLE  |  Game Tech Lab 4기  |  Team 7",
    gameTitle = "엔진 진화 RPG (가제)",
    members = {
        { name = "박석원 (마법사)",   role = "전투 시스템 · 직업 기술 · 모듈 아키텍처" },
        { name = "김종곤 (활 딜러)",  role = "엔진 진화 시스템 · 렌더링 · 카메라 · 에셋" },
        { name = "고준원 (바바리안)", role = "스테이지 9종 · 지형 · 적 콘텐츠 · 상태 유지" },
        { name = "황성민 (회피 탱커)", role = "진화 UI · 스토리 · 사운드 · 전투 연출" },
    },
    coaches = {
        { name = "백승현 코치님 (사제)",   role = "소프트 스킬 · 상점 제출하세요" },
        { name = "임정환 코치님 (성기사)", role = "진화 연동 강화 버프" },
    },
}

-- 프롤로그 만화 3컷: 게임잼 마감 -> 307호 발표 -> 엔진 속으로 빨려 들어감.
-- image는 대화창 뒤에 화면 가득 까는 컷 그림이다. 끝나면 나선 암전 뒤 INTRO_DIALOGUE로 이어진다.
local INTRO_COMIC = {
    {
        banner = "PROLOGUE  |  1주차 게임잼 마감",
        speaker = "7팀",
        line1 = "...됐다! 게임잼 작업이 드디어 끝났어.",
        line2 = "이제 오늘 발표만 하면 진짜 끝이야. 벌써부터 너무 기대된다!",
        image = "Content/UI/JRPG/Textures/Intro/T_Intro_Cut1.jpg",
    },
    {
        banner = "PROLOGUE  |  307호 앞",
        speaker = "7팀",
        line1 = "후... 막상 307호 앞에 서니까 발표가 너무 무섭다.",
        line2 = "그래도 이 발표만 끝나면 드디어 잘 수 있어. 생각만 해도 행복해...",
        image = "Content/UI/JRPG/Textures/Intro/T_Intro_Cut2.jpg",
    },
    {
        banner = "PROLOGUE  |  발표 시작",
        speaker = "7팀",
        line1 = "안녕하세요, 7팀 발표 시작하겠습니다. 저희가 만든 게임은...",
        line2 = "어... 어? 화면이 왜 이러지? 몸이... 빨려 들어간다?!",
        image = "Content/UI/JRPG/Textures/Intro/T_Intro_Cut3.png",
    },
}

-- 1장: 오프닝(갇힘)
local INTRO_DIALOGUE = {
    {
        banner = "OPENING  |  1주차 엔진 속 7팀",
        speaker = "고준원 (바바리안)",
        line1 = "잠깐... 여기가 어디야? 바닥도 평평하고 다들 단색 큐브잖아!",
        line2 = "우리가 만든 1주차 엔진 안에 7팀이랑 코치님들까지 갇혀 버렸어.",
        camPos = FVector(-20.0, -9.5, 4.2),
        camTarget = FVector(-14.0, 1.0, 1.4),
    },
    {
        banner = "OPENING  |  엔진 진화의 단서",
        speaker = "황성민 (회피 탱커)",
        line1 = "저 앞의 보스만 혼자 텍스처를 입고 있네. 보스를 쓰러뜨리면 엔진 기능을 되찾을 수 있겠어.",
        line2 = "텍스처, 3D, 오디오, 지형까지... 주차별 과제를 하나씩 되살려야 수료로 돌아갈 수 있다!",
        camPos = FVector(-8.5, -9.0, 4.8),
        camTarget = FVector(6.0, 0.0, 1.2),
    },
    {
        banner = "OPENING  |  전투와 파티 교체",
        speaker = "박석원 (마법사 · 대기)",
        line1 = "공격 타이밍에 [SPACE], 적 공격은 [A/D/W/S] 회피나 [E] 쳐내기로 막고 공용 AP를 쌓아!",
        line2 = "나는 일단 대기할게. 필요할 때 [5 / Q]로 교체 투입해 줘. 체력은 음료 자판기에서 채울 수 있어.",
        camPos = FVector(16.0, -10.5, 5.5),
        camTarget = FVector(26.5, 0.0, 1.8),
    },
    {
        banner = "STAGE 1  |  입소 첫날",
        speaker = "김종곤 (활 딜러)",
        line1 = "좋아, 7팀 전원 집합. 1주차 단색 세상부터 뚫고 나가자!",
        line2 = "조작법은 언제든 [F1]으로 볼 수 있어. 먼저 앞쪽 적부터 처리하고 길을 열자.",
        camPos = FVector(-15.5, -6.5, 2.8),
        camTarget = FVector(-17.5, 0.0, 1.4),
    },
}

-- 1장: 중간 장면 (진화 중반부). STORY.evolve_5 / evolve_7로 재생된다.
local MID_DIALOGUE = {
    {
        banner = "EVOLUTION 5 / 9  |  애니메이션 해금",
        speaker = "백승현 코치님 (사제)",
        line1 = "다들 움직여요! 임정환 코치님도 드디어 굳었던 몸이 풀리셨네요.",
        line2 = "그런데 이 아래 식당 쪽은 왜 이렇게 깜깜하죠? 불이 하나도 안 보여요.",
    },
    {
        banner = "EVOLUTION 7 / 9  |  그림자 해금",
        speaker = "임정환 코치님 (성기사)",
        line1 = "그림자가 돌아오니 세상에 깊이가 생겼군. 정문 위 상층으로 이어지는 길도 보인다.",
        line2 = "군고구마라떼 한 모금으로 숨 고르고 올라가자. 위층에서 불꽃 튀는 소리가 들린다.",
    },
}

-- 1장: 엔딩(수료)
local ENDING_DIALOGUE = {
    {
        banner = "ENDING  |  수료 심사 통과",
        speaker = "고준원 (바바리안)",
        line1 = "해냈다! 최종 보스 '수료 심사'까지 완전히 돌파했어!",
        line2 = "1주차 단색 도형에서 시작했는데, 이제 빛이랑 그림자, 지형까지 전부 살아 숨 쉬네.",
        camPos = FVector(20.5, -8.0, 3.8),
        camTarget = FVector(26.5, 0.0, 1.4),
    },
    {
        banner = "ENDING  |  정글 수료 축하",
        speaker = "백승현 코치님 (사제)",
        line1 = "7팀 전원 수료를 축하합니다! 밤새워 쌓아 올린 엔진 기능이 마지막 전투에서 빛을 발했네요.",
        line2 = "이제 정글 시그니처 음료랑 군고구마라떼 한 잔씩 들고 원래 세상으로 돌아갑시다!",
        camPos = FVector(-12.0, -9.5, 4.4),
        camTarget = FVector(-15.5, 2.0, 1.4),
    },
    {
        banner = "ENDING  |  BACK TO REALITY",
        speaker = "김종곤 (활 딜러)",
        line1 = "크래프톤 정글 게임테크랩 4기 7팀 — 15주간의 여정, 여기서 완료!",
        line2 = "이제 스태프롤과 최종 누적 스코어·랭크를 확인해 주세요.",
        camPos = FVector(-6.0, -13.0, 7.5),
        camTarget = FVector(4.0, 0.0, 1.2),
    },
}

-- 스태프롤 (실제 7팀 멤버 + 코치님 + 폰트/엔진 크레딧)
local STAFF_ROLL_PAGES = {
    {
        header = "STAFF ROLL  |  PROJECT",
        lines = {
            TEAM_CREDITS.gameTitle .. "  (그래픽 진화 타이밍 턴제 RPG)",
            TEAM_CREDITS.cohort,
            "",
            "Powered by HITORI ENGINE (Week 15)",
            "1주차 단색 도형에서 완성형 3D 지형 월드까지",
            "",
            "크래프톤 정글 게임테크랩 4기 7팀",
        },
    },
    {
        header = "STAFF ROLL  |  TEAM 7",
        lines = {
            "DEVELOPMENT TEAM  (7팀)",
            TEAM_CREDITS.members[1].name .. "  -  " .. TEAM_CREDITS.members[1].role,
            TEAM_CREDITS.members[2].name .. "  -  " .. TEAM_CREDITS.members[2].role,
            TEAM_CREDITS.members[3].name .. "  -  " .. TEAM_CREDITS.members[3].role,
            TEAM_CREDITS.members[4].name .. "  -  " .. TEAM_CREDITS.members[4].role,
            "",
            "SPECIAL THANKS : " .. TEAM_CREDITS.coaches[1].name .. "  /  " .. TEAM_CREDITS.coaches[2].name,
        },
    },
    {
        header = "STAFF ROLL  |  EVOLUTION FEATURES",
        lines = {
            "ENGINE EVOLUTION PIPELINE (STAGE 1 ~ 9)",
            "1. 텍스처   2. 3D 원근 카메라   3. 오디오",
            "4. 스태틱 메시   5. 스켈레탈 애니메이션",
            "6. 라이팅 + 노멀 맵   7. 그림자",
            "8. 파티클 이펙트   9. 하이트필드 지형",
            "",
            "FONT : Pretendard  /  Galmuri11 (SIL OFL 1.1)",
        },
    },
    {
        header = "STAFF ROLL  |  THANK YOU",
        lines = {
            "THANK YOU FOR PLAYING!",
            "",
            TEAM_CREDITS.cohort,
            "수료를 축하합니다!",
            "",
            "잠시 후 최종 결과와 랭크 화면으로 이동합니다...",
            "[Space / Enter / 클릭] 으로 결과 보기",
        },
    },
}

-- 한 줄 튜토리얼 문구 (4장: 새 메커니즘 첫 조우 시 1회 표시)
local TUTORIAL_LINES = {
    attack     = "공격 타이밍 바가 중앙 판정 칸에 닿을 때 [SPACE]를 누르세요! (Perfect: AP +1)",
    dodge_lr   = "빨간 칸 경고가 뜨면 타격 직전 [A / D]로 회피하세요!",
    parry      = "타격 직전 [E]를 누르면 쳐내기로 반격하고 파티 AP +1을 얻습니다!",
    swap       = "[5 / Q]로 대기 멤버와 교체할 수 있습니다. (출전 쓰러짐 시 턴 소모 없이 교체)",
    dodge_3d   = "3D 해금! 수평 베기는 [W] 점프 또는 [S] 숙이기로 회피하세요!",
    audio_cue  = "오디오 해금! 공격 직전 예고음에 맞춰 회피하거나 쳐내세요!",
    shadow_cue = "그림자 해금! 바닥 그림자가 가장 커지는 순간에 맞춰 회피·쳐내기하세요!",
    element    = "파티클 해금! 불 속성은 회피, 전기 속성은 쳐내기로만 막을 수 있습니다!",
}

-- 진화 해금 문구 (3.4 진화표 1~9단계)
local EVOLUTION_NOTICES = {
    [1] = {
        kicker = "EVOLUTION 1 / 9",
        title  = "텍스처 기능 획득!",
        sub    = "단색 벽에 숨겨져 있던 문이 드러납니다. 적의 무늬로 공격 방향을 읽으세요.",
    },
    [2] = {
        kicker = "EVOLUTION 2 / 9",
        title  = "3D 원근 카메라 획득!",
        sub    = "높이 축이 열립니다! 점프[W]·숙이기[S] 회피와 위층 계단이 해금됩니다.",
    },
    [3] = {
        kicker = "EVOLUTION 3 / 9",
        title  = "오디오 기능 획득!",
        sub    = "세상에 소리가 돌아옵니다. 소리가 나는 비밀 통로와 공격 예고음을 들으세요.",
    },
    [4] = {
        kicker = "EVOLUTION 4 / 9",
        title  = "스태틱 메시 기능 획득!",
        sub    = "도형 블록이 실제 모델로 바뀝니다. 적 무기 모양으로 공격 방향을 예측하세요.",
    },
    [5] = {
        kicker = "EVOLUTION 5 / 9",
        title  = "스켈레탈 + 애니메이션 획득!",
        sub    = "캐릭터가 살아 움직입니다. 적의 예비동작과 페인트 공격을 주의하세요.",
    },
    [6] = {
        kicker = "EVOLUTION 6 / 9",
        title  = "빛 + 노멀 맵 기능 획득!",
        sub    = "조명이 켜지고 벽 요철이 드러납니다. 성기사의 빛 강화가 활성화됩니다.",
    },
    [7] = {
        kicker = "EVOLUTION 7 / 9",
        title  = "그림자 기능 획득!",
        sub    = "그림자로만 보이는 투명 발판이 나타납니다. 공중 낙하 그림자를 주시하세요.",
    },
    [8] = {
        kicker = "EVOLUTION 8 / 9",
        title  = "파티클 이펙트 획득!",
        sub    = "화려한 이펙트와 속성 공격이 해금됩니다. 불은 회피, 전기는 쳐내기로 막으세요.",
    },
    [9] = {
        kicker = "EVOLUTION 9 / 9",
        title  = "지형 기능 획득!",
        sub    = "평평하던 캠퍼스가 솟아오르며 최종 무대 '수료 심사'로 향하는 길이 열립니다.",
    },
}

-- 동료 합류 문구 (5.1 합류 시점 확정안)
local JOIN_NOTICES = {
    seunghyun = {
        kicker = "NEW ALLY JOINED",
        title  = "사제 · 백승현 코치님 합류!",
        sub    = "소프트 스킬(판정 창 완화)과 '상점 제출하세요'(전체 회복)를 사용할 수 있습니다.",
    },
    jeonghwan = {
        kicker = "NEW ALLY JOINED",
        title  = "성기사 · 임정환 코치님 합류!",
        sub    = "지금까지 얻은 엔진 기능에 따라 아군 강화 효과가 누적됩니다.",
    },
}

-- 새 게임 오프닝이 끝나고 필드에 처음 들어설 때 띄우는 안내 토스트 (jrpg_field.lua M.Enter)
-- 조작은 전투 첫 조우 한 줄 안내(TUTORIAL_LINES)와 [F1] 도움말이 가르친다.
local FIELD_WELCOME_TOAST = "앞쪽 적부터 처치하고 보스에게서 엔진 기능을 되찾자! (조작법 [F1] · 교체 [Q])"

-- 필드 HUD 기본 목표 문구 (jrpg_ui.lua RefreshFieldHUD, Run.objectiveText가 없을 때)
local FIELD_OBJECTIVE_DEFAULT = "목표: 엔진 속 적을 물리치고 보스에게서 다음 기능을 획득하세요."

-- ============================================================================
-- 스토리 장면 (여기에 글만 쓰면 게임에 나온다)
-- ============================================================================
-- 키 이름이 "언제 나오는지"를 정한다. 키가 없으면 그 시점엔 아무것도 안 나온다.
-- 같은 장면은 한 판에 한 번만 나온다. 대사 중엔 전투/필드가 멈추고, 끝나면 하던 곳으로 돌아간다.
--
--   evolve_<1..9>               진화 n단계가 된 직후                      자동 (Evo.OnChanged)
--   stage_<1..9 | final>        그 스테이지 필드에 들어갈 때               C: Present.OnFieldEnter(stageId)
--   battle_<s1..s9_boss|final_boss>  보스 전투가 시작될 때                 A/C: Present.OnBattleStart({ isBoss = true, storyKey = encounterId })
--   join_<seunghyun|jeonghwan>  동료가 합류한 직후                         A/C: Present.OnHeroJoined(heroId)
--   ending_graduation           최종 보스 격파 후 수료식 연출               A/B/D: Present.PlayStory("ending_graduation", ...)
--
-- 장면 한 칸 = 대화창 한 장.  banner(상단 제목) · speaker(이름) · line1 · line2
-- 이모지와 글꼴에 없는 특수 기호는 쓰지 않는다 (Galmuri11 / Pretendard 공통 글리프만 사용).
local STORY = {
    -- ---------------------------------------------------------------- 진화 직후 (1~9단계)
    -- 조작·규칙 설명은 진화 배너(EVOLUTION_NOTICES)와 TUTORIAL_LINES가 맡는다.
    -- 여기서는 되살아난 캠퍼스를 본 캐릭터의 반응과 다음 구역으로 가는 실마리만 말한다.
    evolve_1 = {   -- 정문 로터리 (1스테이지 보스 직후)
        {
            banner  = "EVOLUTION 1 / 9  |  텍스처 해금",
            speaker = "황성민 (회피 탱커)",
            line1   = "바닥에 보도블록 무늬가 돌아왔어! 로터리도 자판기도 원래 색을 찾았네.",
            line2   = "여기, 진짜 우리 정글 캠퍼스였구나. 알고 나니까 오히려 더 소름 돋는다.",
        },
    },
    evolve_2 = {   -- 본관 동쪽 길 끝
        {
            banner  = "EVOLUTION 2 / 9  |  3D 원근 카메라 해금",
            speaker = "고준원 (바바리안)",
            line1   = "화면이 기울면서 건물이 위로 솟았어! 본관이 몇 층짜리였는지 이제야 보이네.",
            line2   = "기숙사 정원 쪽 길도 열렸다. 그런데... 다들 왜 이렇게 조용하지?",
        },
    },
    evolve_3 = {   -- 기숙사 정원
        {
            banner  = "EVOLUTION 3 / 9  |  오디오 해금",
            speaker = "김종곤 (활 딜러)",
            line1   = "들린다! 바람 소리, 발소리, 의자 끄는 소리까지 정원이 다시 시끄러워졌어.",
            line2   = "백승현 코치님 목소리도 다시 들려! 이제 기도문이 우리한테 닿겠어.",
        },
    },
    evolve_4 = {   -- 본관 1층 로비 앞
        {
            banner  = "EVOLUTION 4 / 9  |  스태틱 메시 해금",
            speaker = "박석원 (마법사)",
            line1   = "기둥도 유리 로비도 연못도 전부 진짜 모델이 됐어! 이게 우리 본관이지.",
            line2   = "그런데 모양이 생기자마자 임정환 코치님 몸이 굳어 버렸어! 꼼짝을 못 하셔.",
        },
    },
    evolve_5 = { MID_DIALOGUE[1] },   -- 지하 중정
    evolve_6 = {   -- B1 공용 식당
        {
            banner  = "EVOLUTION 6 / 9  |  빛과 노멀 맵 해금",
            speaker = "임정환 코치님 (성기사)",
            line1   = "불이 들어왔다! 식판, 의자, 벽 요철까지 전부 또렷하게 보이는군.",
            line2   = "빛이 생겼으니 내 강화도 본격적으로 힘을 낸다. 이제 밖으로 나가 보자.",
        },
    },
    evolve_7 = { MID_DIALOGUE[2] },   -- 본관 서남쪽 주차구역
    evolve_8 = {   -- 정문 위 상층
        {
            banner  = "EVOLUTION 8 / 9  |  파티클 이펙트 해금",
            speaker = "박석원 (마법사)",
            line1   = "불꽃이랑 전기 입자가 사방에서 튄다! 엔진이 거의 다 살아났어.",
            line2   = "남은 건 지형 하나야. 기숙사 옆 농구장 쪽에서 땅 울리는 소리가 들려.",
        },
    },
    evolve_9 = {   -- 농구장
        {
            banner  = "EVOLUTION 9 / 9  |  하이트필드 지형 해금",
            speaker = "고준원 (바바리안)",
            line1   = "땅이 솟구친다! 평평하던 캠퍼스에 언덕이 생기고 그 위로 길이 열렸어!",
            line2   = "엔진 기능 9종을 전부 되찾았다. 이제 저 위에서 '수료 심사'만 남았어!",
        },
    },

    -- ---------------------------------------------------------------- 스테이지 입장 (1~9 + 최종)
    -- 장소는 JRPG_JungleCampus.scene의 Enc_s<N>_* 배치 기준. 스테이지 N은 진화 N-1단계 세상이다.
    -- 여기서는 장소 분위기와 아직 빠진 기능, 보스의 복선만 말한다.
    stage_1 = {   -- 정문 로터리 (진화 0: 단색 도형)
        {
            banner  = "STAGE 1  |  정문 로터리",
            speaker = "고준원 (바바리안)",
            line1   = "온통 회색 판이랑 단색 큐브뿐인데... 저 자판기 모양은 어디서 많이 봤단 말이지.",
            line2   = "로터리 저편에 혼자 무늬를 두른 녀석이 서 있어. 저게 이 세상의 열쇠 같아.",
        },
    },
    stage_2 = {   -- 본관 동쪽 길 (진화 1: 텍스처, 아직 2D)
        {
            banner  = "STAGE 2  |  본관 옆길",
            speaker = "황성민 (회피 탱커)",
            line1   = "무늬가 돌아오니까 알겠다. 여긴 본관 옆길이고, 끝까지 가면 기숙사야.",
            line2   = "그런데 길 끝에서 혼자 입체로 빙글빙글 도는 녀석이 보여. 평면 세상에서 저게 왜...?",
        },
    },
    stage_3 = {   -- 기숙사 정원 (진화 2: 3D, 소리 없음)
        {
            banner  = "STAGE 3  |  기숙사 정원",
            speaker = "김종곤 (활 딜러)",
            line1   = "밤마다 다 같이 떠들던 기숙사 정원 테이블인데, 아무 소리도 안 나.",
            line2   = "백승현 코치님이 계속 기도문을 외우시는데 소리가 없으니 닿지를 않아. 소리를 되찾자!",
        },
    },
    stage_4 = {   -- 본관 1층 로비 앞 필로티 (진화 3: 소리, 아직 도형)
        {
            banner  = "STAGE 4  |  본관 1층 로비",
            speaker = "박석원 (마법사)",
            line1   = "본관 로비 앞이야. 소리는 돌아왔는데 기둥도 사람도 아직 도형 덩어리네.",
            line2   = "로비 안쪽에서 쇠붙이 끄는 소리가 들려. 혼자 진짜 무기를 든 녀석이 있나 봐.",
        },
    },
    stage_5 = {   -- 본관 지하 중정 (진화 4: 모델, 애니메이션 없음)
        {
            banner  = "STAGE 5  |  지하 중정",
            speaker = "황성민 (회피 탱커)",
            line1   = "지하 중정까지 내려왔어. 여기도 다들 모델은 멀쩡한데 마네킹처럼 굳어 있네.",
            line2   = "저 안쪽에서 혼자 팔다리를 움직이는 녀석이 있어. 저걸 잡아야 임정환 코치님도 풀려나!",
        },
    },
    stage_6 = {   -- B1 공용 식당 (진화 5: 애니메이션, 조명 없음)
        {
            banner  = "STAGE 6  |  B1 공용 식당",
            speaker = "백승현 코치님 (사제)",
            line1   = "B1 공용 식당이에요. 밥 냄새는 나는데 조명이 하나도 안 들어오네요.",
            line2   = "어둠 저편에서 혼자 번쩍이는 게 보여요. 저 빛을 되찾으면 불이 켜질 거예요.",
        },
    },
    stage_7 = {   -- 본관 서남쪽 주차구역 (진화 6: 조명, 그림자 없음)
        {
            banner  = "STAGE 7  |  본관 옆 주차구역",
            speaker = "김종곤 (활 딜러)",
            line1   = "밖으로 나오니 햇빛은 쨍한데... 이상해. 나무에도 사람에도 그림자가 없어.",
            line2   = "잔디밭 저쪽에 그림자만 홀로 떠다니는 게 보여. 저 녀석이 다 가져간 거야.",
        },
    },
    stage_8 = {   -- 정문 위 상층 (진화 7: 그림자, 파티클 없음)
        {
            banner  = "STAGE 8  |  정문 위 상층",
            speaker = "임정환 코치님 (성기사)",
            line1   = "정문 위 상층이다. 발밑이 높으니 그림자로 발판을 확인하며 움직여라.",
            line2   = "안쪽에서 불꽃과 전기를 두른 녀석이 기다린다. 속성 대응을 준비해 둬.",
        },
    },
    stage_9 = {   -- 기숙사 옆 농구장 (진화 8: 파티클, 지형 평평)
        {
            banner  = "STAGE 9  |  농구장",
            speaker = "고준원 (바바리안)",
            line1   = "밤마다 공 튀기던 농구장이다. 그런데 땅이 너무 평평해서 오히려 어색하네.",
            line2   = "코트 한가운데서 땅을 쥐고 흔드는 녀석이 있어. 저게 마지막 기능 보스야!",
        },
    },
    stage_final = {   -- 솟아오른 언덕 (진화 9)
        {
            banner  = "FINAL STAGE  |  수료 심사장",
            speaker = "황성민 (회피 탱커)",
            line1   = "정문 로터리 단색 큐브에서 시작해서 캠퍼스 한 바퀴를 전부 우리 손으로 되살렸어.",
            line2   = "자판기에서 마지막 정비 마치고, 여섯 명 다 같이 수료 심사를 돌파하자!",
        },
    },

    -- ---------------------------------------------------------------- 보스 전투 개시 (1~9 + 최종)
    battle_s1_boss = {
        {
            banner  = "BOSS 1  |  텍스처 수호자",
            speaker = "황성민 (회피 탱커)",
            line1   = "단색 세상에서 혼자 무늬를 입은 녀석이야. 이 세상 무늬를 전부 가져간 범인 같아.",
            line2   = "몸에 그려진 무늬 방향이 곧 공격 방향이야. 보고 [A/D]로 피하거나 [E]로 쳐내자!",
        },
    },
    battle_s2_boss = {
        {
            banner  = "BOSS 2  |  3D 큐브 수호자",
            speaker = "고준원 (바바리안)",
            line1   = "평면 세상에서 혼자 3D로 돌고 있잖아! 저 녀석이 높이 축을 쥐고 있어.",
            line2   = "우린 아직 2D라 위아래로 못 피해. 수평 공격은 [E] 쳐내기로 정면 돌파다!",
        },
    },
    battle_s3_boss = {
        {
            banner  = "BOSS 3  |  공명의 수호자",
            speaker = "김종곤 (활 딜러)",
            line1   = "고요한 정원에서 저 녀석한테서만 소리가 울려! 우리 목소리까지 삼킨 범인이야.",
            line2   = "타격 직전에 예고음이 들려. 소리에 맞춰 회피하거나 쳐내자!",
        },
    },
    battle_s4_boss = {
        {
            banner  = "BOSS 4  |  메시 집행자",
            speaker = "박석원 (마법사)",
            line1   = "도형 세상에서 혼자 진짜 대검을 들고 있어! 저 모델, 우리 에셋 폴더에서 훔친 거 아냐?",
            line2   = "무기 모양을 보면 가로 베기인지 내려찍기인지 읽혀. AP가 모이면 기술로 몰아치자!",
        },
    },
    battle_s5_boss = {
        {
            banner  = "BOSS 5  |  움직이는 인형사",
            speaker = "고준원 (바바리안)",
            line1   = "다 굳은 중정에서 혼자 팔다리를 흔들고 있어! 가짜 돌진 페인트도 섞어 쓴대!",
            line2   = "속임수에 먼저 누르면 입력이 잠겨. 진짜 타격 순간까지 눈을 떼지 마!",
        },
    },
    battle_s6_boss = {
        {
            banner  = "BOSS 6  |  눈부신 광원",
            speaker = "백승현 코치님 (사제)",
            line1   = "식당 조명을 전부 삼킨 녀석이군요. 섬광이 터지는 순간에 놀라지 마세요.",
            line2   = "판정이 까다로우면 제 소프트 스킬로 타이밍 창을 넓혀 드리겠습니다.",
        },
    },
    battle_s7_boss = {
        {
            banner  = "BOSS 7  |  그림자 군주",
            speaker = "김종곤 (활 딜러)",
            line1   = "세상의 그림자를 독차지한 녀석이야! 뛰어올랐다 내려찍으니 바닥 그림자를 봐!",
            line2   = "그림자가 가장 커지는 순간에 맞춰 [E] 쳐내기를 넣으면 크게 반격할 수 있어.",
        },
    },
    battle_s8_boss = {
        {
            banner  = "BOSS 8  |  원소 폭풍",
            speaker = "임정환 코치님 (성기사)",
            line1   = "아직 아무도 못 쓰는 파티클을 혼자 두른 녀석이다! 속성 표시를 절대 놓치지 마라.",
            line2   = "화염은 회피로 피하고, 전기는 [E] 쳐내기로 받아쳐라. 강화는 내가 걸어 주마!",
        },
    },
    battle_s9_boss = {
        {
            banner  = "BOSS 9  |  대지의 조율자",
            speaker = "박석원 (마법사)",
            line1   = "농구 코트째로 땅을 뒤흔드는 마지막 기능 보스야! 지금까지 본 기믹이 전부 섞여 나와.",
            line2   = "교체와 버프를 총동원하자. 지형 기능만 되찾으면 수료 심사로 가는 길이 열린다!",
        },
    },
    battle_final_boss = {
        {
            banner  = "FINAL BOSS  |  수료 심사",
            speaker = "고준원 (바바리안)",
            line1   = "드디어 '수료 심사'다! 15주 동안 만든 엔진 기능이 전부 시험대에 오른다!",
            line2   = "7팀 전원, 코치님들까지 출격! 완벽한 타이밍과 쳐내기로 수료증을 따내자!",
        },
    },

    -- ---------------------------------------------------------------- 동료 합류 (자동 호출)
    join_seunghyun = {
        {
            banner  = "NEW ALLY  |  백승현 코치님 합류",
            speaker = "백승현 코치님 (사제)",
            line1   = "소리가 돌아오니 이제야 기도가 닿네요. 지금부터는 저도 전투에 나설게요.",
            line2   = "판정이 빡빡하면 소프트 스킬, 위급하면 '상점 제출하세요'로 도와 드릴게요!",
        },
    },
    join_jeonghwan = {
        {
            banner  = "NEW ALLY  |  임정환 코치님 합류",
            speaker = "임정환 코치님 (성기사)",
            line1   = "굳어 있는 동안 너희가 싸우는 건 다 보고 있었다. 이제 나도 앞에 서지.",
            line2   = "되찾은 기능이 많을수록 내 강화도 세진다. 남은 주차도 끝까지 밀어붙이자!",
        },
    },

    -- ---------------------------------------------------------------- 엔딩 수료식 (완성된 세계 카메라 -> 수료식 -> 크레딧)
    ending_graduation = {
        {
            banner  = "GRADUATION CEREMONY  |  완성된 세계",
            speaker = "백승현 코치님 (사제)",
            line1   = "빛과 그림자, 파티클과 지형까지... 여러분이 만든 엔진 세계가 완전히 되살아났습니다.",
            line2   = "크래프톤 정글 게임테크랩 4기 7팀, 15주간의 수료 심사를 전원 통과하셨습니다!",
        },
        {
            banner  = "GRADUATION CEREMONY  |  수료 소감",
            speaker = "임정환 코치님 (성기사)",
            line1   = "1주차 단색 도형에서 멈추지 않고 끝까지 완성해 낸 끈기가 오늘의 결과를 만들었다.",
            line2   = "이제 정글 시그니처 음료와 군고구마라떼로 축배를 들고, 스태프롤로 여정을 마무리하자!",
        },
    },
}

-- 엔딩 수료식 컷 구성 메타데이터 (B 카메라 연출 · C 씬 배치 · D STORY-02 공유 기준)
local ENDING_GRADUATION_BEATS = {
    {
        id          = "panorama",
        durationSec = 4.0,
        cameraHint  = "완성된 Stage 9 / 최종 무대 전경 패닝 (지형, 조명, 그림자, 파티클 강조)",
        dialogueKey = nil,
    },
    {
        id          = "ceremony_victory",
        durationSec = nil,
        cameraHint  = "파티 6인 정렬 미디엄 샷 (팀원 4인 + 코치 2인)",
        dialogueKey = "ENDING_DIALOGUE",
    },
    {
        id          = "ceremony_speech",
        durationSec = nil,
        cameraHint  = "코치 2인 클로즈업 후 전체 축하 와이드 샷",
        dialogueKey = "ending_graduation",
    },
    {
        id          = "staff_roll",
        durationSec = nil,
        cameraHint  = "완성된 월드 천천히 회전 배경 + JRPG_Credits 페이지 순차 재생",
        dialogueKey = "STAFF_ROLL_PAGES",
    },
    {
        id          = "final_result",
        durationSec = nil,
        cameraHint  = "JRPG_Result 최종 스코어 및 랭크(S/A/B/C) 화면 전환",
        dialogueKey = nil,
    },
}

return {
    TEAM_CREDITS = TEAM_CREDITS,
    STORY = STORY,
    INTRO_COMIC = INTRO_COMIC,
    INTRO_DIALOGUE = INTRO_DIALOGUE,
    MID_DIALOGUE = MID_DIALOGUE,
    ENDING_DIALOGUE = ENDING_DIALOGUE,
    ENDING_GRADUATION_BEATS = ENDING_GRADUATION_BEATS,
    STAFF_ROLL_PAGES = STAFF_ROLL_PAGES,
    TUTORIAL_LINES = TUTORIAL_LINES,
    EVOLUTION_NOTICES = EVOLUTION_NOTICES,
    JOIN_NOTICES = JOIN_NOTICES,
    FIELD_WELCOME_TOAST = FIELD_WELCOME_TOAST,
    FIELD_OBJECTIVE_DEFAULT = FIELD_OBJECTIVE_DEFAULT,
}

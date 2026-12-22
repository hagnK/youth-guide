# 청년 맞춤 정책 가이드

온통청년 공고에서 **내 조건에 맞는 정책과 추천 이유**를 함께 보여 주는 웹·Android 앱입니다. 주거·취업·금융 등 8개 분야를 탐색하고, 관심 있는 정책의 모집 시작일과 마감일에 알림을 받을 수 있습니다.

[실행 방법](#실행-방법) · [추천 방식](#추천-방식) · [인프라 구조](#인프라-구조) · [데이터베이스](#데이터베이스) · [AI 추천 흐름](#ai-추천-흐름) · [테스트](#테스트)

| 맞춤 정책 | AI 챗봇 |
| :---: | :---: |
| <img src="docs/screenshots/policy-matches.png" width="390" alt="서울 강남구에 사는 만 26세 구직자에게 연령, 거주 지역, 취업 상태가 일치한 이유를 보여 주는 정책 카드"> | <img src="docs/screenshots/policy-chat.png" width="390" alt="정책 추천과 자립 가이드를 선택하고 주거, 취업, 금융 지원에 관해 질문할 수 있는 AI 챗봇"> |

## 사용 예시

1. **조건 선택** — 첫 화면에서 생년월일과 거주 지역을 입력합니다. 활동 상태와 연간 소득은 선택 사항입니다. 바로 검색하려면 **전체 정책 둘러보기**를 누릅니다.
2. **정책 찾기** — **정책** 탭에서 `주거`와 `모집 중`을 선택하거나 **AI 챗봇 → 정책 추천**에서 “내 조건에 맞는 주거 지원을 찾아줘.”라고 질문합니다.
3. **신청 조건 확인** — 추천 카드에서 내 조건과 맞는 항목을 살펴봅니다. 상세 화면의 **공식 안내 확인하기**를 눌러 최종 신청 자격과 제출 서류를 확인합니다.
4. **일정 알림 받기** — 신청 기간이 정해진 정책에서 알림을 켜면 모집 시작일, 마감 3일 전, 마감 당일에 푸시 알림을 받을 수 있습니다.

신청 준비 과정은 **나만 보는 메모**로 기기에 저장할 수 있습니다. 다른 사람과 경험을 나누려면 **공개 후기**를 작성하세요. 후기를 수정하거나 삭제할 때는 작성 시 설정한 4자리 비밀번호가 필요합니다.

## 추천 방식

| 화면 | 어떤 정보를 사용하나요? | 결과 |
| --- | --- | --- |
| **맞춤 정책** | 기기에서 나이·거주지와 입력한 활동 상태·소득을 공고 조건과 비교합니다. | 현재 검색 결과에서 최대 3건을 골라 조건별 추천 이유를 표시합니다. |
| **AI 챗봇 → 정책 추천** | 질문을 바탕으로 서버가 정책을 검색합니다. 저장된 조건 중 만 나이와 시군구 코드만 검색에 씁니다. | Gemini가 검색 결과를 설명합니다. 서버는 실제로 조회한 정책만 카드로 보여 줍니다. |
| **AI 챗봇 → 자립 가이드** | 일반적인 자립 관련 질문과 대화 맥락을 사용합니다. | “처음 자취할 때 무엇부터 준비해야 해?” 같은 질문에 준비 순서를 안내합니다. |

**개인정보 처리**

- 프로필, 저장한 정책, 개인 메모는 사용 중인 브라우저나 기기에 보관합니다. **내 정보 → 로그아웃**에서 지울 수 있습니다.
- 정책 추천 서버는 저장된 나이와 시군구 값을 Gemini에 전달하지 않습니다. 직접 입력한 대화는 Google AI에 전송되므로 이름·연락처·소득 같은 개인정보는 입력하지 마세요.

## 실행 방법

Flutter 3.47.3 이상(Dart 3.13.3 이상)과 Chrome을 준비합니다. 앱은 팀에서 배포한 Firebase 서비스를 사용합니다. 앱만 실행할 때는 별도의 서버 설치나 API 키 입력이 필요 없습니다.

```sh
git clone https://github.com/hagnK/youth-guide.git
cd youth-guide
flutter pub get
flutter run -d chrome
```

- **예시 프로필** — 첫 화면 오른쪽 위의 사람 아이콘을 누르면 서울 강남구에 거주하는 취업 준비생의 조건으로 시작합니다. 위 화면처럼 추천 이유를 바로 확인할 수 있습니다.
- **Android** — Android SDK를 설치하고 기기나 에뮬레이터를 연결한 뒤 `flutter run`으로 실행합니다.

## 인프라 구조

Flutter 앱은 **정책 목록을 Cloud Firestore에서 직접 읽고** 기기에서 검색과 조건 비교를 처리합니다. AI 상담, 공개 후기, 일정 알림은 **Cloud Functions**를 거칩니다. 서버는 TypeScript와 Node.js 22로 구현했으며 서울 리전(`asia-northeast3`)에서 실행됩니다.

[![Flutter 앱과 Firebase 서비스, 온통청년 및 Gemini API의 연결 구조](docs/diagrams/firebase-architecture.svg)](docs/diagrams/firebase-architecture.svg)

- **인증과 API 키** — AI 질문, 공개 후기 작성, 알림 설정 시 Firebase Authentication으로 익명 로그인합니다. 서버는 Secret Manager에서 온통청년과 Gemini 키를 필요한 함수에만 제공합니다. [서버 함수와 인증 처리](functions/src/index.ts)
- **매일 04시 · 정책 수집** — `syncPolicies`가 [온통청년 Open API](https://www.youthcenter.go.kr/cmnFooter/openapiIntro/oaiDoc)에서 공고를 수집하고, 지역 코드와 신청 조건을 정리해 새 정책 목록을 발행합니다. [수집 코드](functions/src/youthcenter.ts) · [정책 데이터 정리](functions/src/policy.ts)
- **매일 09시 · 일정 알림** — `sendPolicyAlarms`가 기기별로 등록한 정책과 모집 일정을 대조합니다. 같은 정책의 알림은 하루에 한 번만 발송하도록 날짜와 정책 ID로 중복을 확인합니다. [발송 로직](functions/src/alarms.ts)

### 데이터베이스

Firestore 보안 규칙은 앱에 `policyCatalog`의 읽기만 허용합니다. 공개 후기도 서버 함수를 통해 읽고 쓰며, 프로필·저장한 정책·개인 메모는 기기의 SharedPreferences에 보관합니다. [접근 규칙](firestore.rules) · [기기 저장소](lib/repositories/app_storage.dart)

| Firestore 컬렉션과 문서 | 저장 내용과 용도 |
| --- | --- |
| `policyCatalog` → `current` | 현재 공개한 버전, 정책 수, 묶음 수, 동기화 시각 |
| `policyCatalog` → `{version}` → `chunks` | 버전별로 나눠 저장한 정책 목록과 정렬 순서 |
| `policyReviews` · `reviewLimits` | 정책별 공개 후기와 사용자별·앱 전체 일일 작성 횟수 |
| `aiUsage` | 사용자별·앱 전체 AI 질문 횟수와 만료 시각 |
| `policyAlarms` → `{기기 키}` | 앱 설치 ID를 기준으로 관리하는 알림 신청 목록 |
| `policyAlarms` → `{기기 키}` → `alarmInbox` | 해당 기기의 최근 30일 알림 내역 |

**정책을 갱신하는 동안에도 한 버전만 읽습니다.** 서버는 새 버전의 모든 묶음을 저장한 뒤 `current`를 변경합니다. 갱신 직전에 조회를 시작한 앱을 위해 직전 버전도 보관합니다. 앱은 해당 버전의 묶음이 캐시에 모두 있으면 재사용하고, 일부라도 빠졌으면 서버에서 다시 받습니다. [버전 발행](functions/src/catalog.ts) · [앱의 목록 조회](lib/repositories/firestore_policy_repository.dart)

### AI 추천 흐름

“내 조건에 맞는 주거 지원을 찾아줘”라고 질문하면 `recommendPolicies`가 사용자별·앱 전체 일일 한도를 확인하고 정책 목록을 준비합니다. 아래는 서버가 목록을 새로 읽고 한 번 검색해 답변하는 경우입니다.

[![Cloud Functions가 Firestore에서 정책을 조회하고 Gemini가 답변에 포함한 정책 ID를 검증하는 순서](docs/diagrams/policy-recommendation-sequence.svg)](docs/diagrams/policy-recommendation-sequence.svg)

실선 화살표는 요청을, 점선 화살표는 응답을 나타냅니다. Cloud Functions 열의 상자는 서버가 직접 처리하는 단계입니다.

1. **검색 조건 적용** — Gemini가 `search_policies` 호출을 요청하면 서버가 인자를 검증합니다. 질문에 나이나 지역을 직접 지정하면 해당 조건을 우선합니다. [검색 조건과 필터](functions/src/search.ts)
2. **추천 근거 확인** — 서버는 마감됐거나 조건이 명확히 맞지 않는 공고를 제외하고 후보를 Gemini에 전달합니다. 답변에 포함된 정책 ID 중 실제 검색 결과에 있는 ID만 최대 5개까지 앱에 보냅니다. [추천과 ID 검증](functions/src/recommend.ts)
3. **정책 카드 표시** — 앱은 반환된 ID를 정책 목록과 연결해 처음에는 최대 3건을 보여 줍니다. 나머지는 **더 보기**로 펼치고, 각 카드를 눌러 공고와 신청 링크를 확인할 수 있습니다. [추천 카드](lib/widgets/ai_policy_cards.dart)

**맞춤 정책** 화면은 기기에서 최대 3건을 선별합니다. **자립 가이드**는 정책 검색 도구 없이 일반적인 자립 질문에 답합니다. [기기 내 추천](lib/controllers/policy_controller.dart) · [자립 가이드](functions/src/guide.ts)

## 테스트

프로젝트 루트에서 실행합니다. 서버 테스트에는 Node.js 22와 npm이 필요합니다.

```sh
# Flutter 앱
flutter test

# Cloud Functions
npm --prefix functions ci
npm --prefix functions test
```

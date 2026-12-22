# 청년 맞춤 정책 가이드

주거·취업·금융 등 8개 분야의 온통청년 공고를 검색하는 웹·Android 앱입니다. 추천 카드에서 **내 정보와 일치하는 신청 조건**을 확인하고 관심 있는 정책의 모집 일정을 알림으로 받을 수 있습니다.

[실행 방법](#실행-방법) · [추천 방식](#추천-방식) · [인프라 구조](#인프라-구조) · [데이터베이스](#데이터베이스) · [AI 추천 흐름](#ai-추천-흐름) · [테스트](#테스트)

| 맞춤 정책 | AI 챗봇 |
| :---: | :---: |
| <img src="docs/screenshots/policy-matches.png" width="390" alt="서울 강남구 거주자의 연령·지역·취업 상태가 공고 조건과 일치하는 이유를 보여 주는 추천 카드"> | <img src="docs/screenshots/policy-chat.png" width="390" alt="정책 추천과 자립 가이드 탭, 주거·취업·금융 지원에 관한 예시 질문"> |

## 실행 방법

Flutter 3.47.3 이상(Dart 3.13.3 이상)과 Chrome을 준비합니다. 저장소에 팀의 Firebase 연결 설정이 포함되어 있어 **앱 실행 시 API 키를 따로 입력할 필요가 없습니다.**

```sh
git clone https://github.com/hagnK/youth-guide.git
cd youth-guide
flutter pub get
flutter run -d chrome
```

**Android**에서 실행하려면 Android SDK를 설치하고 기기나 에뮬레이터를 연결한 뒤 `flutter run`을 실행합니다.

**서버를 직접 운영할 때**는 자체 Firebase 프로젝트에 앱을 연결하고 온통청년·Gemini API 키를 Secret Manager에 등록합니다. 모델과 사용 한도 등 서버 환경 변수를 설정한 뒤 Cloud Functions와 Firestore 접근 규칙·인덱스를 배포합니다. [환경 변수](functions/src/index.ts) · [배포 설정](firebase.json)

## 추천 방식

첫 화면에서 생년월일과 거주 지역을 입력하세요. 오른쪽 위 **사람 아이콘**을 누르면 예시 프로필로 추천을 체험할 수 있습니다. **전체 정책 둘러보기**를 선택하면 개인 조건 입력을 건너뜁니다.

| 화면 | 사용 예시 | 동작 |
| --- | --- | --- |
| 맞춤 정책 | 모집 중인 주거 지원 찾기 | 기기에서 나이와 지역을 공고 조건과 비교해 최대 3건을 추천합니다. 활동 상태와 소득을 입력하면 함께 반영합니다. |
| AI 챗봇 → 정책 추천 | “내 조건에 맞는 주거 지원을 찾아줘.” | 서버가 공고를 검색하고 Gemini가 최대 5건을 추천합니다. 3건을 넘으면 **더 보기**로 펼칠 수 있습니다. |
| AI 챗봇 → 자립 가이드 | “처음 자취할 때 무엇부터 준비해야 해?” | 정책 검색 없이 대화 내용을 바탕으로 자립 준비를 안내합니다. |

최종 신청 자격과 제출 서류는 상세 화면의 **공식 안내 확인하기**에서 확인하세요. 신청 기간이 정해진 공고에서 **일정 알림 받기**를 켜면 모집 시작일, 마감 3일 전, 마감 당일에 알려 드립니다.

### 개인정보와 공개 범위

- **기기 저장** — 프로필, 저장한 정책, 개인 메모는 현재 브라우저나 기기에 보관합니다. **내 정보 → 로그아웃**에서 지울 수 있습니다.
- **공개 후기** — 로그아웃 후에도 다른 이용자에게 보입니다. 수정·삭제할 때는 작성 시 설정한 4자리 비밀번호가 필요합니다.
- **AI 대화** — 정책 추천 시 저장된 조건 중 만 나이와 시군구 코드만 서버 검색에 사용합니다. 이 값은 Gemini에 전달하지 않습니다. 직접 입력한 대화는 Gemini에 전송되므로 이름·연락처·소득 등은 입력하지 마세요.

## 인프라 구조

Flutter 앱은 Cloud Firestore에서 정책 목록을 직접 읽습니다. AI 상담, 공개 후기, 일정 알림은 서울 리전(`asia-northeast3`)의 Cloud Functions가 처리합니다. 서버는 TypeScript와 Node.js 22를 사용합니다.

[![Flutter 앱과 Firebase 서비스, 온통청년 및 Gemini API의 연결 구조](docs/diagrams/firebase-architecture.svg)](docs/diagrams/firebase-architecture.svg)

- **정책 수집** — 매일 오전 4시(한국 시간)에 `syncPolicies`가 [온통청년 Open API](https://www.youthcenter.go.kr/cmnFooter/openapiIntro/oaiDoc)에서 공고를 수집하고 지역 코드와 신청 조건을 정리합니다. [수집 로직](functions/src/youthcenter.ts)
- **알림 발송** — 매일 오전 9시(한국 시간)에 `sendPolicyAlarms`가 모집 일정을 확인합니다. 앱 설치별로 날짜와 정책 ID를 대조해 중복 발송을 방지합니다. [발송 로직](functions/src/alarms.ts)
- **인증** — AI 질문, 공개 후기 작성, 알림 설정에는 Firebase 익명 인증을 사용합니다. [서버 함수](functions/src/index.ts)

### 데이터베이스

앱에서 직접 읽을 수 있는 Firestore 데이터는 `policyCatalog`뿐입니다. 쓰기 작업과 나머지 데이터 조회는 서버 함수를 거칩니다. [Firestore 접근 규칙](firestore.rules)

| Firestore 경로 | 용도 |
| --- | --- |
| <code>policyCatalog/<wbr>current</code> | 현재 버전, 정책 수, 묶음 수, 동기화 시각 |
| <code>policyCatalog/<wbr>{version}/<wbr>chunks</code> | 버전별 정책 묶음 |
| `policyReviews` | 정책별 공개 후기 |
| `reviewLimits` | 사용자별·앱 전체 일일 후기 작성 횟수 |
| `aiUsage` | 사용자별·앱 전체 일일 AI 질문 횟수 |
| <code>policyAlarms/<wbr>{fidHash}</code> | 앱 설치별 알림 신청 목록 |
| <code>policyAlarms/<wbr>{fidHash}/<wbr>alarmInbox</code> | 최근 30일 동안 받은 알림 중 최신 50건 |

`{fidHash}`는 Firebase 설치 ID(FID)를 SHA-256으로 해시한 문서 ID입니다. 알림 설정은 앱 설치 단위로 관리합니다. [문서 ID 생성](functions/src/alarms.ts#L70)

서버는 새 버전의 정책 묶음을 모두 저장한 뒤 `current`를 갱신합니다. 갱신 직전에 조회를 시작한 앱도 목록을 끝까지 읽을 수 있도록 직전 버전을 보관합니다. [버전 발행](functions/src/catalog.ts) · [목록 조회](lib/repositories/firestore_policy_repository.dart)

### AI 추천 흐름

`recommendPolicies`는 일일 사용 한도를 확인하고 정책 목록을 준비합니다. 아래는 서버가 Firestore에서 목록을 읽고 한 번 검색해 답변하는 예시입니다.

[![서버가 인증과 사용량을 확인하고 정책을 검색한 뒤 Gemini 답변의 정책 ID를 검증하는 순서](docs/diagrams/policy-recommendation-sequence.svg)](docs/diagrams/policy-recommendation-sequence.svg)

- **검색** — Gemini가 `search_policies` 호출을 요청하면 서버가 검색 조건을 검증합니다. 마감됐거나 조건이 명확히 맞지 않는 공고는 제외합니다. 일부 조건이 불분명한 공고는 후보에 남기고 확인할 항목을 안내합니다. [검색 필터](functions/src/search.ts)
- **카드 검증** — 서버는 Gemini 답변에 포함된 정책 ID를 실제 검색 결과와 대조합니다. 앱은 검증된 ID에 해당하는 공고만 카드로 표시합니다. [ID 검증](functions/src/recommend.ts) · [추천 카드](lib/widgets/ai_policy_cards.dart)

## 테스트

저장소 루트에서 실행합니다. 서버 테스트에는 Node.js 22와 npm이 필요합니다.

```sh
# Flutter 앱
flutter test

# Cloud Functions
npm --prefix functions ci
npm --prefix functions test
```

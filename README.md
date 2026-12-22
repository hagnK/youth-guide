# 청년 맞춤 정책 가이드 (7조)

2030 청년에게 맞는 정책을 찾아 주고 자립 준비를 돕는 Flutter 앱입니다.

## 실행 방법

1. **Flutter 3.47.3 이상**(Dart 3.13.3 이상)을 설치합니다. `flutter --version`으로 확인하고, 버전이 낮으면 `flutter upgrade`를 실행합니다.
2. 압축을 풀고 프로젝트 폴더에서 아래 명령을 실행합니다.

```powershell
flutter pub get
flutter run -d chrome
```

- 정책 데이터와 AI 서버는 이미 Firebase에 배포되어 있습니다. 실행만 하면 바로 실제 정책과 두 AI를 사용할 수 있습니다.
- Android 기기나 에뮬레이터에서 실행할 때는 `flutter run`을 입력하고 기기를 고르면 됩니다. Android SDK가 필요하며, 처음 빌드할 때는 시간이 몇 분 걸립니다.
- iOS·macOS·Windows 앱은 설정되어 있지 않습니다. 웹(Chrome)이나 Android로 실행합니다.

## 알아둘 점

- **AI 사용량:** 모든 팀원이 같은 Gemini 무료 사용량과 앱의 하루 사용 한도를 함께 씁니다. 테스트할 때는 질문을 꼭 필요한 만큼만 합니다.
- **웹 실행:** 웹에서도 개인 조건, 저장한 정책, 나만 보는 메모가 그 브라우저에 남아 새로고침해도 그대로입니다. 지우려면 `내 정보 → 로그아웃`을 누릅니다.
- **비밀 키:** 프로젝트 파일에 API 키를 넣지 않습니다. 온통청년 키와 Gemini 키는 서버(Secret Manager)에만 보관합니다. `lib/firebase_options.dart`와 `android/app/google-services.json`은 Firebase 앱 설정이며 비밀 키가 아닙니다.
- **서버 코드(`functions`):** 앱 실행에는 필요하지 않습니다. 서버 배포는 Firebase 프로젝트 권한이 있는 담당자만 합니다.
- **`flutter analyze`:** 폴더 경로에 한글이 있으면 분석 도구가 비정상 종료될 수 있습니다. 앱 실행과는 관계없으며, 영문 경로에 복사해서 실행하면 됩니다.
- **라이브러리 정리:** 제출본은 AI(Claude Code)로 코드를 분석해 쓰지 않는 라이브러리 2개를 뺐습니다. `cupertino_icons`는 어디서도 쓰지 않았고, `flutter_datetime_picker_plus`는 앱에서 열리지 않는 예전 맞춤 정책 화면에서만 써서 그 화면 파일 3개와 함께 뺐습니다. 서버(`functions`) 라이브러리는 모두 쓰고 있어 그대로 두었습니다. 배포용으로 빌드하면 `CupertinoIcons` 글꼴을 찾지 못했다는 경고가 한 줄 나오지만, 앱이 그 아이콘을 쓰지 않아 동작에는 영향이 없습니다.

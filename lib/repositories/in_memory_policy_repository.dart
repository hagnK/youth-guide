import '../models/policy.dart';
import 'policy_repository.dart';

/// Local examples, not a live policy feed. Official entry links were checked
/// on 2026-11-06; availability and individual eligibility must be rechecked.
class InMemoryPolicyRepository implements PolicyRepository {
  const InMemoryPolicyRepository();

  static const List<Policy> _policies = [
    Policy(
      id: '1',
      name: '청년 월세 한시 특별지원',
      keyword: '주거',
      description: '독립한 청년의 주거비 부담을 줄이는 월세 지원입니다.',
      supportContent: '월 최대 20만 원의 월세 지원',
      supervisingOrganization: '국토교통부 · 복지로',
      applicationUrl: 'https://www.bokjiro.go.kr/ssis-tbu/twataa/wlfareInfo/moveTWAT52011M.do?wlfareInfoId=WLF00004661',
      sourceUrl: 'https://blog.bokjiro.go.kr/m/1828',
      isExample: true,
      minAge: 19,
      maxAge: 34,
      requirements: ['소득 확인 필요', '무주택·별도 거주 확인 필요'],
      recruitmentStatus: '2026년 정기 모집 마감',
      deadline:
          '2026년 정기 접수: 3월 30일 ~ 5월 29일 16시 (마감). 추가 모집 여부는 공식 공고에서 확인해 주세요.',
      applicationMethod:
          '복지로 서비스 화면에서 공고와 접수 여부를 확인한 뒤 본인 인증하여 신청하거나 주소지 행정복지센터를 방문해 주세요.',
      documents: ['임대차계약 및 월세 납부 증빙', '가족관계·소득·재산 관련 서류 등 공식 공고의 제출 목록 확인'],
    ),
    Policy(
      id: '2',
      name: '청년도약계좌',
      keyword: '금융',
      description: '청년의 중장기 자산 형성을 지원했던 금융 상품입니다. 현재 신규 가입은 종료되었습니다.',
      supportContent: '기존 가입자의 정부 기여금 및 이자 혜택',
      supervisingOrganization: '서민금융진흥원',
      applicationUrl: '',
      sourceUrl: 'https://fill4young.kinfa.or.kr/yla/main',
      isExample: true,
      minAge: 19,
      maxAge: 34,
      requirements: ['소득 확인 필요', '기존 가입 여부 확인 필요'],
      recruitmentStatus: '신규 가입 종료',
      deadline: '신규 가입은 2025년 12월 31일 종료되었습니다. 기존 가입자 안내는 공식 출처에서 확인해 주세요.',
      applicationMethod:
          '신규 가입을 받지 않습니다. 기존 계좌 유지·심사 안내는 서민금융진흥원과 가입 은행에서 확인해 주세요.',
      documents: ['기존 가입자에게 필요한 서류는 취급 은행 안내 확인'],
    ),
    Policy(
      id: '3',
      name: '국민취업지원제도',
      keyword: '취업',
      description: '구직자의 취업 준비를 돕는 상담·교육과 유형별 수당을 제공합니다.',
      supportContent: '취업 지원 서비스 및 유형별 구직촉진수당',
      supervisingOrganization: '고용노동부 · 고용24',
      applicationUrl:
          'https://www.work24.go.kr/ua/z/z/1300/selectEmssRqutIntro.do',
      sourceUrl: 'https://www.work24.go.kr/ua/z/z/1300/selectEmssRqutIntro.do',
      isExample: true,
      minAge: 15,
      maxAge: 69,
      requirements: ['취업 상태 확인 필요', '소득·재산 확인 필요'],
      deadline: '상시 신청 안내가 있으나 유형별 선발과 예산, 접수 상황은 고용24에서 확인해 주세요.',
      applicationMethod: '고용24에서 제도 안내와 필수 교육을 확인하고 구직등록 후 취업지원신청을 진행해 주세요. 거주지 관할 고용센터에서도 신청할 수 있습니다.',
      documents: [
        '취업지원 신청서',
        '개인정보 제공 및 행정정보 공동이용 동의서',
        '필요한 경우 소득·재산·취업경험 증빙',
      ],
    ),
    Policy(
      id: '4',
      name: '청년 전세보증금 반환보증 보증료 지원',
      keyword: '주거',
      description: '전세보증금 반환보증에 가입한 임차인의 보증료 부담을 줄입니다.',
      supportContent: '전세보증금 반환보증 보증료 지원',
      supervisingOrganization: '국토교통부 · 거주지 지자체',
      applicationUrl: 'https://www.gov.kr/portal/rcvfvrSvc/dtlEx/161300000103',
      sourceUrl: 'https://www.gov.kr/portal/rcvfvrSvc/dtlEx/161300000103',
      isExample: true,
      requirements: ['소득 확인 필요', '무주택·보증 가입 확인 필요'],
      deadline: '지자체별 예산 소진 시 조기 마감할 수 있어요. 거주지의 현재 접수 여부를 확인해 주세요.',
      applicationMethod:
          '정부24 서비스 화면에서 거주지 접수와 신청 방법을 확인하거나 관할 시·군·구청 또는 주민센터에 문의해 주세요.',
      documents: ['보증서와 보증료 납부 증빙', '임대차계약서·소득 증빙·통장 사본 등 지자체별 제출 서류 확인'],
    ),
    Policy(
      id: '5',
      name: '청년 창업 지원 사업',
      keyword: '창업',
      description: '예비 창업자와 초기 기업을 위한 사업을 살펴보는 예시 항목입니다.',
      supportContent: '사업별 창업 자금·교육·상담 지원',
      supervisingOrganization: '중소벤처기업부 · 창업진흥원',
      applicationUrl: '',
      sourceUrl: 'https://www.k-startup.go.kr/web/main/index.do',
      isExample: true,
      requirements: ['사업별 연령 확인 필요', '창업 단계 확인 필요'],
      deadline: '개별 사업을 선택한 뒤 모집 기간을 확인해 주세요.',
      applicationMethod: '이 항목은 특정 모집 공고가 아닙니다. K-Startup의 사업공고에서 원하는 사업을 선택하면 해당 신청 절차를 확인할 수 있어요.',
      documents: ['개별 공고의 사업계획서·사업자 증빙 등 제출 목록 확인'],
    ),
    Policy(
      id: 'demo-independence-start',
      name: '청년 자립 시작 지원 (가상)',
      keyword: '주거',
      description: '개인 정보에 따른 추천을 체험하는 가상 정책입니다. 실제 지원 사업이 아닙니다.',
      supportContent:
          '가상 혜택: 자립 준비 상담과 주거 생활 안내를 제공하는 예시입니다. 실제 혜택은 제공되지 않습니다.',
      supervisingOrganization: '가상 정책 · 운영 기관 없음',
      applicationUrl: '',
      sourceUrl: '',
      isExample: true,
      isDemo: true,
      region: '전국',
      minAge: 19,
      maxAge: 39,
      requirements: ['가상 조건: 활동 상태·소득 제한 없음'],
      isRecruiting: false,
      recruitmentStatus: '테스트용 · 실제 모집 없음',
      deadline: '가상 정책이므로 실제 신청 기간이 없습니다.',
      applicationMethod: '추천 기능을 체험하기 위한 데이터로 신청할 수 없습니다.',
      documents: ['가상 정책 · 제출 서류 없음'],
      eligibility: PolicyEligibility(isComplete: true, isVerified: false),
    ),
  ];

  @override
  Future<List<Policy>> getPolicies({bool refresh = false}) async => _policies;
}

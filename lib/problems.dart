import 'ui/services.dart';

/// What the button under a problem does.
enum Fix { retry, login, original, site, repick, storage, report }

class Problem {
  const Problem(this.title, this.detail, this.fix, this.action, {this.short});
  final String title;
  final String detail;
  final Fix fix;
  final String action;

  /// Few words for a list row; the title when null.
  final String? short;

  String get brief => short ?? title;
}

/// Turns a native failure code into one plain sentence and the one step that helps.
Problem problemFor(
  String code,
  Service service, {
  String? message,
  bool signedIn = false,
  bool saving = false,
  double share = 0,
}) {
  final name = service.name;
  final canSignIn = service.login != null;
  const open = '원본 열기';
  switch (code) {
    case 'login_required' when !canSignIn:
      return const Problem(
        '공개되지 않은 글이에요',
        '이 사이트는 로그인해서 받는 기능이 아직 없어요. 공개된 글은 받을 수 있어요.',
        Fix.original,
        open,
      );
    case 'login_required' when signedIn:
      return const Problem(
        '이 계정으로는 볼 수 없는 글이에요',
        '로그인은 되어 있어요. 이 글을 볼 수 있는 계정인지 확인해 주세요.',
        Fix.login,
        '다른 계정으로 로그인',
      );
    case 'login_required':
      return Problem(
        '$name에 로그인하면 받을 수 있어요',
        '공개되지 않은 글이에요. 로그인이 확인되면 바로 이어서 받아요.',
        Fix.login,
        '로그인하고 받기',
        short: '로그인이 필요해요',
      );
    case 'bot_check':
      return Problem(
        '$name에서 사람인지 확인하려고 해요',
        canSignIn
            ? '로그인하면 대부분 풀려요. VPN을 쓰고 있다면 끄고 다시 시도해 주세요.'
            : 'VPN을 끄거나 다른 네트워크에서 다시 시도해 주세요.',
        canSignIn ? Fix.login : Fix.retry,
        canSignIn ? '로그인하고 받기' : '다시 시도',
        short: '사이트가 확인을 요청했어요',
      );
    case 'age_restricted':
      return Problem(
        '나이 확인이 필요한 글이에요',
        '원본 사이트에서 나이를 확인한 계정으로 로그인해 주세요.',
        canSignIn ? Fix.login : Fix.original,
        canSignIn ? '로그인하기' : open,
      );
    case 'membership':
      return Problem(
        '멤버십이 있어야 볼 수 있어요',
        '구매했거나 가입한 계정으로 로그인하면 받을 수 있어요.',
        canSignIn ? Fix.login : Fix.original,
        canSignIn ? '그 계정으로 로그인' : open,
      );
    case 'network':
      return Problem(
        '연결이 끊겼어요',
        saving && share > .01
            ? '${(share * 100).round()}%까지 받아 뒀어요. 그다음부터 이어서 받아요.'
            : '인터넷 연결을 확인하고 다시 시도해 주세요.',
        Fix.retry,
        saving && share > .01 ? '이어서 받기' : '다시 시도',
      );
    case 'analysis_timeout':
      return Problem(
        '$name에서 답이 오지 않아요',
        '다시 시도하면 대부분 더 빨리 확인돼요.',
        Fix.retry,
        '다시 시도',
      );
    case 'private_address':
      return const Problem(
        '이 폰에서 사이트가 막혀 있어요',
        'VPN, 광고 차단 앱, 비공개 DNS를 끄고 다시 시도해 주세요.',
        Fix.retry,
        '다시 시도',
      );
    case 'rate_limit':
      return const Problem(
        '사이트가 잠깐 막아 두었어요',
        '짧은 시간에 여러 번 요청하면 생겨요. 조금 뒤에 다시 시도해 주세요.',
        Fix.retry,
        '다시 시도',
      );
    case 'media_missing':
      return const Problem(
        '원본이 없어졌어요',
        '글이 지워졌거나 스토리 시간이 지났을 수 있어요.',
        Fix.original,
        '원본 열어 보기',
      );
    case 'format_unavailable':
      return const Problem(
        '이 화질은 이제 없어요',
        '사이트에서 이 화질을 더는 주지 않아요. 다른 화질은 받을 수 있어요.',
        Fix.repick,
        '다른 화질 고르기',
      );
    case 'unsupported':
      return Problem(
        '글 하나의 링크가 필요해요',
        '프로필이나 목록 주소로는 받을 수 없어요. 글을 연 뒤 그 주소를 복사해 주세요.',
        service.home.isEmpty ? Fix.original : Fix.site,
        service.home.isEmpty ? open : '$name 열기',
      );
    case 'drm':
      return const Problem(
        '보호된 영상이라 저장할 수 없어요',
        '원본 사이트에서만 재생할 수 있는 영상이에요.',
        Fix.original,
        '원본에서 보기',
      );
    case 'storage_space':
      return const Problem(
        '저장 공간이 모자라요',
        '자리를 비우고 다시 시도하거나, 저장할 곳을 바꿔 주세요.',
        Fix.storage,
        '저장할 곳 바꾸기',
      );
    case 'storage_permission':
      return const Problem(
        '저장할 폴더를 열 수 없어요',
        '폴더가 옮겨졌거나 권한이 풀렸어요. 폴더를 다시 골라 주세요.',
        Fix.storage,
        '폴더 다시 고르기',
      );
    case 'operation_busy':
      return const Problem(
        '파일을 옮기는 중이에요',
        '옮기기가 끝난 뒤에 다시 시도해 주세요.',
        Fix.retry,
        '다시 시도',
      );
    case 'name_conflict':
      return const Problem(
        '같은 이름이 이미 있어요',
        '다른 이름을 넣어 주세요.',
        Fix.retry,
        '다시 시도',
      );
    case 'canceled':
      return const Problem(
        '확인을 멈췄어요',
        '다시 시도하면 처음부터 확인해요.',
        Fix.retry,
        '다시 시도',
      );
    case 'engine':
      return const Problem(
        'Fetchy가 이 사이트를 못 읽었어요',
        '사이트가 바뀌었을 수 있어요. 앱을 업데이트하거나 진단 파일을 보내 주세요.',
        Fix.report,
        '진단 파일 보내기',
      );
    case 'operation' || '':
      return const Problem(
        '받지 못했어요',
        '잠시 뒤에 다시 시도해 주세요. 계속 안 되면 설정에서 진단 파일을 보낼 수 있어요.',
        Fix.retry,
        '다시 시도',
      );
    default:
      // Short native messages for picker and setting errors are already plain Korean.
      return Problem(message ?? '받지 못했어요', '다시 시도해 주세요.', Fix.retry, '다시 시도');
  }
}

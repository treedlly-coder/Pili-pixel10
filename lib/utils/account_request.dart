import 'package:PiliPlus/models/common/account_type.dart';

/// One instance per independent query. Even a fresh login with the same UID
/// replaces the account object and must invalidate the previous response.
final class AccountRequest {
  int _revision = 0;

  bool Function() begin(Object Function() current) {
    final owner = current();
    final revision = ++_revision;
    return () => revision == _revision && identical(current(), owner);
  }

  void cancel() => _revision++;
}

/// Copy the live role assignments before saving replacement credentials.
/// Never assign roles for a different account or silently enable a new one.
Set<AccountType> assignedRoles(int mid, int Function(AccountType) activeMid) => {
  for (final role in AccountType.values)
    if (mid > 0 && activeMid(role) == mid) role,
};

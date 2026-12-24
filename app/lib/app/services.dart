import 'package:flutter/widgets.dart';

import '../data/local_repositories.dart';
import '../data/store.dart';
import '../domain/domain.dart';

/// Everything the screens may use. Put together once, here; a test can put in its own.
class AppServices {
  const AppServices({required this.patients, required this.team, required this.groups, required this.audit, required this.backups});

  AppServices.local(Store store)
      : this(
          patients: LocalPatients(store),
          team: LocalTeam(store),
          groups: LocalGroups(store),
          audit: LocalAuditLog(store),
          backups: LocalBackups(store),
        );

  final PatientRepository patients;
  final TeamRepository team;
  final GroupRepository groups;
  final AuditLog audit;
  final BackupRepository backups;
}

/// Hands the services to every screen, above the navigator. Works in initState too.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});
  final AppServices services;

  static AppServices of(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.services;

  @override
  bool updateShouldNotify(AppScope old) => services != old.services;
}

extension AppServicesOf on BuildContext {
  AppServices get services => AppScope.of(this);
}

/// Gives a screen's state the services as [app], still usable while it saves on closing.
mixin UsesServices<T extends StatefulWidget> on State<T> {
  late final AppServices app;

  @override
  void initState() {
    super.initState();
    app = context.services;
  }
}

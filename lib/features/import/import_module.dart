import 'package:cgpa_calculator/app/deferred.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/features/import/erp_import_page.dart' deferred as pages;
import 'package:cgpa_calculator/shared/settings_item.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// The Settings "Import grades from ERP" row, tapping [onTap].
Widget erpImportRow(VoidCallback onTap) => KeyedSubtree(
  key: tourKey('set.erp'),
  child: SettingsItem(
    icon: Icons.school_outlined,
    label: 'Import grades from ERP',
    value: '.pdf',
    chevron: false,
    onTap: onTap,
  ),
);

final _lib = DeferredLib(() => pages.loadLibrary());

Widget _page([VoidCallback? onDone]) =>
    _lib.page(() => pages.ErpImportPage(onDone: onDone));

/// The ERP import: its row under Settings › Your data (web only).
final importModule = FeatureModule(
  id: 'import',
  // The web-only import; anywhere else a link goes Home.
  routes: [
    GoRoute(
      path: 'import',
      redirect: (_, _) => kIsWeb ? null : Routes.home,
      // The setup step passes its onDone as `extra`; a link has none.
      builder: (_, s) => _page(s.extra as VoidCallback?),
    ),
  ],
  bare: {Routes.erpImport: (_, e) => _page(e as VoidCallback?)},
  settingsEntries: [
    SettingsEntry(
      id: 'erp_import',
      order: 10,
      section: SettingsSection.data,
      visible: () => kIsWeb,
      builder:
          (context) => erpImportRow(
            () => openRoute(
              context,
              Routes.erpImport,
              _page,
            ),
          ),
    ),
  ],
);

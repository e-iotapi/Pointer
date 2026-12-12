import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/features/import/erp_import_page.dart';
import 'package:cgpa_calculator/shared/settings_item.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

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

/// The ERP import: its row under Settings › Your data (web only).
final importModule = FeatureModule(
  id: 'import',
  settingsEntries: [
    SettingsEntry(
      id: 'erp_import',
      order: 10,
      section: SettingsSection.data,
      visible: () => kIsWeb,
      builder:
          (context) => erpImportRow(
            () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const ErpImportPage())),
          ),
    ),
  ],
);

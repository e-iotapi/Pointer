#!/usr/bin/env node
// Writes tools/figma/design/nav_graph.json: Pointer's canonical screen inventory, Figma sections,
// prototype starting flows, and button/tab/row/overlay wiring edges for Figma MCP `use_figma`.
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../..');

const navGraph = {
  $schema: 'pointer-nav-graph/v1',
  pilotScreens: ['sem_actual', 's_stats', 's_calendar', 's_more', 'm_admin_home'],
  sections: [
    {
      id: 'student_core',
      title: '1. Student Core',
      screens: [
        'sem_actual', 'sem_compare', 'sem_offshoot', 's_sign_in', 's_setup', 's_pick',
        's_campus', 's_import', 's_stats', 's_stats_degree_25', 's_stats_degree_26', 's_more', 'settings',
      ],
    },
    {
      id: 'marks_calendar',
      title: '2. Marks & Calendar',
      screens: [
        's_marks', 's_course_setup', 's_add_eval', 's_edit_eval', 'd_average_sources',
        'cal_month', 'cal_week', 'cal_day', 'cal_add', 'cal_class', 'cal_change_time',
        'cal_exam_campus', 'cal_exam_time', 'cal_exam_week', 'cal_remove', 'cal_unpublished',
      ],
    },
    {
      id: 'reviews_resources_contrib',
      title: '3. Reviews, Resources & Contribute',
      screens: [
        's_reviews_home', 's_your_reviews', 's_course_reviews', 's_review_form', 's_prof_reviews',
        's_resources', 's_resource_degree', 's_resource_courses', 's_resource_course', 's_resources_empty',
        'b_contribute_home', 'b_contribute_add', 'b_contribute_edit', 'b_contribute_empty',
        'b_contribute_prompt', 'b_apply', 'b_pending', 'b_settings_contribute',
        'b_leaderboard', 'b_leaderboard_empty', 'b_more_board',
        'b_gate_locked', 'b_gate_pick', 'b_gate_switch_confirm',
      ],
    },
    {
      id: 'admin_maintain',
      title: '4. Admin, Approvals & Timetable',
      screens: [
        'm_admin_home', 'm_admin_home_admin', 'm_admin_home_pres', 'm_people', 'm_person',
        'm_grant', 'm_grant_pres', 'm_owners', 'm_contact', 'm_audit', 'm_audit_pres',
        'm_roster', 'm_roster_volunteers', 'm_publish', 'm_analytics', 'm_merge', 'm_merge_pres',
        'm_dept_home', 'm_dept_courses', 'm_dept_profs', 'm_dept_reported', 'm_dept_resources', 'm_dept_reviews',
        'm_cr_home', 'm_scheme_editor', 'm_succession', 'm_succession_confirm',
        'm_open_as', 'm_view_as_dept', 'm_view_as_course', 'm_role_switch', 'm_rep_profile', 'm_representatives',
        'm_timetable', 'm_timetable_view',
        'b_approvals_hub', 'b_approvals', 'b_approvals_links', 'b_approvals_contributors',
        'b_approvals_activity', 'b_approvals_activity_off',
        'tt_controls_owner', 'tt_controls_admin', 'tt_controls_pres',
        'tt_home_owner', 'tt_home_admin', 'tt_home_tap', 'tt_past', 'tt_view_live',
      ],
    },
    {
      id: 'sheets_dialogs',
      title: '5. Sheets & Dialogs',
      screens: [
        'd_add_course', 'd_edit_course', 'd_grade_menu', 'd_confirm', 'd_divergence',
        'd_report_link', 'd_install_guide',
        'b_approvals_confirm', 'b_approvals_reason', 'b_approvals_reject_reason', 'b_approvals_revoke',
      ],
    },
  ],
  flows: [
    { name: '1. Student App', start: 'sem_actual/light' },
    { name: '2. Onboarding', start: 's_sign_in/light' },
    { name: '3. Contribute', start: 'b_contribute_home/light' },
    { name: '4. Admin & Maintain', start: 'm_admin_home/light' },
  ],
  edges: [
    // Global back chevron on pushed screens
    { from: '*', match: { role: 'back' }, type: 'BACK' },
    // Global overlay close/cancel
    { from: 'd_*', match: { textAny: ['Close', 'Cancel', 'Keep', 'Not now'] }, type: 'CLOSE_OVERLAY' },
    { from: 'b_approvals_confirm', match: { textAny: ['Cancel'] }, type: 'CLOSE_OVERLAY' },
    { from: 'b_approvals_reason', match: { textAny: ['Cancel'] }, type: 'CLOSE_OVERLAY' },
    { from: 'b_approvals_reject_reason', match: { textAny: ['Cancel'] }, type: 'CLOSE_OVERLAY' },
    { from: 'b_approvals_revoke', match: { textAny: ['Cancel'] }, type: 'CLOSE_OVERLAY' },

    // Bottom navigation tabs (instant switch across tabs)
    ...[
      ['Actual', 'sem_actual'],
      ['Compare', 'sem_compare'],
      ['Offshoot', 'sem_offshoot'],
      ['More', 's_more'],
    ].flatMap(([label, to]) =>
      ['sem_actual', 'sem_compare', 'sem_offshoot', 's_more']
        .filter((from) => from !== to)
        .map((from) => ({ from, match: { kit: 'AppNav', text: label }, type: 'NAVIGATE', to, transition: 'INSTANT' }))
    ),

    // Home / Semester header & primary actions
    { from: 'sem_actual', match: { text: 'Stats' }, type: 'NAVIGATE', to: 's_stats', transition: 'SLIDE_IN' },
    { from: 'sem_actual', match: { text: 'Calendar' }, type: 'NAVIGATE', to: 's_calendar', transition: 'SLIDE_IN' },
    { from: 'sem_actual', match: { role: 'settings' }, type: 'NAVIGATE', to: 'settings', transition: 'SLIDE_IN' },
    { from: 'sem_actual', match: { role: 'theme_toggle' }, type: 'TOGGLE_MODE' },
    { from: 'sem_actual', match: { text: 'Add' }, type: 'OVERLAY', to: 'd_add_course', position: 'BOTTOM_CENTER' },
    { from: 'sem_actual', match: { textContains: 'Operating Systems' }, type: 'NAVIGATE', to: 's_marks', transition: 'SLIDE_IN' },

    // Onboarding
    { from: 's_sign_in', match: { textContains: 'Continue with Google' }, type: 'NAVIGATE', to: 's_setup', transition: 'SLIDE_IN' },
    { from: 's_setup', match: { textContains: 'Continue' }, type: 'NAVIGATE', to: 'sem_actual', transition: 'SLIDE_IN' },

    // Settings
    { from: 'settings', match: { textContains: 'Campus' }, type: 'NAVIGATE', to: 's_campus', transition: 'SLIDE_IN' },
    { from: 'settings', match: { textContains: 'Import' }, type: 'NAVIGATE', to: 's_import', transition: 'SLIDE_IN' },
    { from: 'settings', match: { textContains: 'Working as' }, type: 'NAVIGATE', to: 'm_role_switch', transition: 'SLIDE_IN' },
    { from: 'settings', match: { textContains: 'Contact' }, type: 'NAVIGATE', to: 'm_contact', transition: 'SLIDE_IN' },
    { from: 'settings', match: { textContains: 'Dark' }, type: 'TOGGLE_MODE' },

    // More hub
    { from: 's_more', match: { text: 'Stats' }, type: 'NAVIGATE', to: 's_stats', transition: 'SLIDE_IN' },
    { from: 's_more', match: { text: 'Calendar' }, type: 'NAVIGATE', to: 's_calendar', transition: 'SLIDE_IN' },
    { from: 's_more', match: { text: 'Reviews' }, type: 'NAVIGATE', to: 's_reviews_home', transition: 'SLIDE_IN' },
    { from: 's_more', match: { text: 'Resources' }, type: 'NAVIGATE', to: 's_resources', transition: 'SLIDE_IN' },
    { from: 's_more', match: { text: 'Leaderboard' }, type: 'NAVIGATE', to: 'b_leaderboard', transition: 'SLIDE_IN' },
    { from: 's_more', match: { text: 'Contribute' }, type: 'NAVIGATE', to: 'b_contribute_home', transition: 'SLIDE_IN' },
    { from: 's_more', match: { text: 'Representatives' }, type: 'NAVIGATE', to: 'm_representatives', transition: 'SLIDE_IN' },
    { from: 's_more', match: { text: 'Past semesters' }, type: 'NAVIGATE', to: 'tt_past', transition: 'SLIDE_IN' },
    { from: 's_more', match: { text: 'Controls' }, type: 'NAVIGATE', to: 'm_admin_home', transition: 'SLIDE_IN' },
    { from: 's_more', match: { text: 'Settings' }, type: 'NAVIGATE', to: 'settings', transition: 'SLIDE_IN' },

    // Marks & Evaluatives
    { from: 's_marks', match: { textContains: 'Grading scheme' }, type: 'NAVIGATE', to: 's_course_setup', transition: 'SLIDE_IN' },
    { from: 's_marks', match: { textContains: 'Averages' }, type: 'NAVIGATE', to: 'd_average_sources', transition: 'SLIDE_IN' },
    { from: 's_marks', match: { textContains: 'Add evaluative' }, type: 'NAVIGATE', to: 's_add_eval', transition: 'SLIDE_IN' },
    { from: 's_marks', match: { textContains: 'Kernel Assignments' }, type: 'NAVIGATE', to: 's_edit_eval', transition: 'SLIDE_IN' },

    // Calendar tabs & actions
    { from: 's_calendar', match: { text: 'Week' }, type: 'NAVIGATE', to: 'cal_week', transition: 'INSTANT' },
    { from: 's_calendar', match: { text: 'Day' }, type: 'NAVIGATE', to: 'cal_day', transition: 'INSTANT' },
    { from: 'cal_month', match: { text: 'Week' }, type: 'NAVIGATE', to: 'cal_week', transition: 'INSTANT' },
    { from: 'cal_month', match: { text: 'Day' }, type: 'NAVIGATE', to: 'cal_day', transition: 'INSTANT' },
    { from: 'cal_week', match: { text: 'Month' }, type: 'NAVIGATE', to: 'cal_month', transition: 'INSTANT' },
    { from: 'cal_week', match: { text: 'Day' }, type: 'NAVIGATE', to: 'cal_day', transition: 'INSTANT' },
    { from: 'cal_day', match: { text: 'Month' }, type: 'NAVIGATE', to: 'cal_month', transition: 'INSTANT' },
    { from: 'cal_day', match: { text: 'Week' }, type: 'NAVIGATE', to: 'cal_week', transition: 'INSTANT' },

    // Reviews & Resources
    { from: 's_reviews_home', match: { textContains: 'CS F372' }, type: 'NAVIGATE', to: 's_course_reviews', transition: 'SLIDE_IN' },
    { from: 's_course_reviews', match: { textContains: 'Write a review' }, type: 'NAVIGATE', to: 's_review_form', transition: 'SLIDE_IN' },
    { from: 's_resources', match: { textContains: 'A7' }, type: 'NAVIGATE', to: 's_resource_degree', transition: 'SLIDE_IN' },
    { from: 's_resources', match: { textContains: 'All courses' }, type: 'NAVIGATE', to: 's_resource_courses', transition: 'SLIDE_IN' },
    { from: 's_resource_degree', match: { textContains: 'CS F372' }, type: 'NAVIGATE', to: 's_resource_course', transition: 'SLIDE_IN' },

    // Contribute
    { from: 'b_contribute_home', match: { textContains: 'Add' }, type: 'NAVIGATE', to: 'b_contribute_add', transition: 'SLIDE_IN' },
    { from: 'b_contribute_prompt', match: { textContains: 'Apply' }, type: 'NAVIGATE', to: 'b_apply', transition: 'SLIDE_IN' },

    // Admin Controls Hub
    { from: 'm_admin_home', match: { text: 'People' }, type: 'NAVIGATE', to: 'm_people', transition: 'SLIDE_IN' },
    { from: 'm_admin_home', match: { text: 'Roster' }, type: 'NAVIGATE', to: 'm_roster', transition: 'SLIDE_IN' },
    { from: 'm_admin_home', match: { text: 'Audit' }, type: 'NAVIGATE', to: 'm_audit', transition: 'SLIDE_IN' },
    { from: 'm_admin_home', match: { text: 'Contributors' }, type: 'NAVIGATE', to: 'b_approvals_hub', transition: 'SLIDE_IN' },
    { from: 'm_admin_home', match: { text: 'Timetable' }, type: 'NAVIGATE', to: 'tt_controls_owner', transition: 'SLIDE_IN' },
    { from: 'm_admin_home', match: { text: 'Analytics' }, type: 'NAVIGATE', to: 'm_analytics', transition: 'SLIDE_IN' },
    { from: 'm_admin_home', match: { text: 'Owners' }, type: 'NAVIGATE', to: 'm_owners', transition: 'SLIDE_IN' },
    { from: 'm_admin_home', match: { text: 'Open as' }, type: 'NAVIGATE', to: 'm_open_as', transition: 'SLIDE_IN' },
    { from: 'm_admin_home', match: { text: 'Publish' }, type: 'NAVIGATE', to: 'm_publish', transition: 'SLIDE_IN' },
    { from: 'm_people', match: { textContains: 'Grant' }, type: 'NAVIGATE', to: 'm_grant', transition: 'SLIDE_IN' },

    // Approvals Hub
    { from: 'b_approvals_hub', match: { text: 'Applications' }, type: 'NAVIGATE', to: 'b_approvals', transition: 'SLIDE_IN' },
    { from: 'b_approvals_hub', match: { text: 'Links' }, type: 'NAVIGATE', to: 'b_approvals_links', transition: 'SLIDE_IN' },
    { from: 'b_approvals_hub', match: { text: 'Contributors' }, type: 'NAVIGATE', to: 'b_approvals_contributors', transition: 'SLIDE_IN' },
    { from: 'b_approvals_hub', match: { text: 'Activity' }, type: 'NAVIGATE', to: 'b_approvals_activity', transition: 'SLIDE_IN' },
    { from: 'b_approvals', match: { text: 'Reject all' }, type: 'OVERLAY', to: 'b_approvals_confirm', position: 'CENTER' },
    { from: 'b_approvals_links', match: { text: 'Reject' }, type: 'OVERLAY', to: 'b_approvals_reason', position: 'BOTTOM_CENTER' },
    { from: 'b_approvals_contributors', match: { text: 'Revoke' }, type: 'OVERLAY', to: 'b_approvals_revoke', position: 'CENTER' },

    // Dept / CR Maintain
    { from: 'm_dept_home', match: { text: 'Courses' }, type: 'NAVIGATE', to: 'm_dept_courses', transition: 'SLIDE_IN' },
    { from: 'm_dept_home', match: { text: 'Professors' }, type: 'NAVIGATE', to: 'm_dept_profs', transition: 'SLIDE_IN' },
    { from: 'm_dept_home', match: { text: 'Resources' }, type: 'NAVIGATE', to: 'm_dept_resources', transition: 'SLIDE_IN' },
    { from: 'm_dept_home', match: { text: 'Reviews' }, type: 'NAVIGATE', to: 'm_dept_reviews', transition: 'SLIDE_IN' },
    { from: 'm_dept_home', match: { text: 'Succession' }, type: 'NAVIGATE', to: 'm_succession', transition: 'SLIDE_IN' },
    { from: 'm_cr_home', match: { textContains: 'Grading scheme' }, type: 'NAVIGATE', to: 'm_scheme_editor', transition: 'SLIDE_IN' },
  ],
};

const outPath = resolve(ROOT, 'tools/figma/design/nav_graph.json');
mkdirSync(dirname(outPath), { recursive: true });
writeFileSync(outPath, JSON.stringify(navGraph, null, 2) + '\n');
console.log(`wrote tools/figma/design/nav_graph.json (${navGraph.sections.reduce((s, x) => s + x.screens.length, 0)} screens, ${navGraph.edges.length} edges)`);

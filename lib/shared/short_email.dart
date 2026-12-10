/// A BITS address without its domain: `f20190001@goa`. Rows show emails in
/// this form (docs/topics/05_ui_and_routing.md, as the user chose).
String shortEmail(String e) => e.split('.bits-pilani.ac.in').first;

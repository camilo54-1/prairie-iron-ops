# Changelog

Changes people using the app would notice. Newest first.

## Unreleased

### Added
- **Warranty claim form** at `/claim`. Customers enter their order number and email, choose the
  product from that order, pick the type of issue (damaged in shipping, missing parts, defect or
  other), describe the problem and attach one JPG or PNG photo (up to 5 MB; required unless the
  issue is "other"). They get a claim reference like `WC-101501`. Location and camera details are
  removed from photos before they are stored.
- The app itself: a Next.js website that runs locally at http://127.0.0.1:3000 and connects to
  the local Supabase database. For now it shows a home page only. The warranty claim form, staff
  sign-in and staff admin follow in later releases.

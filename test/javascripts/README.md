# Choujiang Frontend Tests

Run plugin frontend tests from the Discourse container:

```bash
cd /var/www/discourse
rm -rf app/assets/generated/discourse-choujiang
RAILS_DB=discourse_test BUNDLE_WITHOUT= BUNDLE_WITH=development:test DISCOURSE_DISABLE_BROWSER_SANDBOX=1 \
  bin/qunit --standalone --target discourse-choujiang
```

The generated plugin asset directory is removed first so the test entrypoint is rebuilt with `test/javascripts`.

import test from "node:test";
import assert from "node:assert/strict";
import { actionLabel } from "../src/lib/labels.ts";

test("compound engine actions are named step by step in Arabic, never shown raw", () => {
  assert.equal(actionLabel("createApplicationRecord & issuePaymentInvoice", true), "إنشاء سجل الطلب ثم إصدار فاتورة دفع".replace("إنشاء سجل الطلب", actionLabel("createApplicationRecord", true)));
  assert.doesNotMatch(actionLabel("createApplicationRecord & issuePaymentInvoice", true), /[A-Za-z]/);
  assert.doesNotMatch(actionLabel("processTuitionRefund", true), /[A-Za-z]/);
});

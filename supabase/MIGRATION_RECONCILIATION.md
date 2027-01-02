# ODAY ERP — Supabase migration reconciliation

Generated: 2027-01-02

## Current reconciliation result

- Supabase project: `oday-erp-main` (`aibybjmsrfxkuncrappo`).
- Repository migration files: **163**.
- Applied Supabase migration history entries: **159**.
- Applied migration names with an exact repository filename: **152** (including repeated source filenames where applicable).
- Applied database migrations represented by an alternate source filename: **6**.
- Applied database migrations without a matching source file: **1**.
- The 8 reconciliation migrations added during this pass were applied successfully through Supabase migration tracking; no old migration was replayed just to force a version match.

## Applied database migration crosswalk

| Supabase version | Applied migration name | Repository source |
|---|---|---|
| 20270102004440 | `fix_subscription_waiver_rules` | `20270102000100_fix_subscription_waiver_rules.sql` |
| 20270102004502 | `restrict_security_definer_execution` | `20270102000200_restrict_security_definer_execution.sql` |
| 20270102004524 | `restrict_event_trigger_function_execution` | `20270102000300_restrict_event_trigger_function_execution.sql` |
| 20270102005401 | `erp_accounting_foundation` | `20270102010000_erp_accounting_foundation.sql` |
| 20270102005443 | `erp_default_accounting_setup` | `20270102011000_erp_default_accounting_setup.sql` |
| 20270102005905 | `accounting_controls_and_tax_configuration` | `20270102012000_accounting_controls_and_tax_configuration.sql` |
| 20270102010032 | `opening_balances_and_inventory_opening` | `20270102013000_opening_balances_and_inventory_opening.sql` |
| 20270102011627 | `inventory_valuation_currency_and_period_controls` | `20270102014000_inventory_valuation_currency_and_period_controls.sql` |
| 20270102011656 | `journal_posting_period_and_fx_enforcement` | `20270102015000_journal_posting_period_and_fx_enforcement.sql` |
| 20270102011718 | `posted_document_and_inventory_immutability` | `20270102016000_posted_document_and_inventory_immutability.sql` |
| 20270102011738 | `inventory_stock_integrity_guard` | `20270102017000_inventory_stock_integrity_guard.sql` |
| 20270102011802 | `journal_reversal_workflow` | `20270102018000_journal_reversal_workflow.sql`<br>`20270102044000_journal_reversal_workflow.sql` |
| 20270102012111 | `sales_purchase_accounting_posting` | `20270102019000_sales_purchase_accounting_posting.sql` |
| 20270102012152 | `expense_and_cash_voucher_posting` | `20270102020000_expense_and_cash_voucher_posting.sql` |
| 20270102012222 | `cash_transfer_and_financial_reports` | `20270102021000_cash_transfer_and_financial_reports.sql` |
| 20270102012257 | `payroll_accounting_posting` | `20270102022000_payroll_accounting_posting.sql` |
| 20270102012316 | `periodic_financial_report_functions` | `20270102023000_periodic_financial_report_functions.sql` |
| 20270102012730 | `sales_purchase_returns` | `20270102024000_sales_purchase_returns.sql` |
| 20270102012748 | `return_quantity_guards` | `20270102025000_return_quantity_guards.sql` |
| 20270102012816 | `posting_locks_and_fiscal_closure` | `20270102026000_posting_locks_and_fiscal_closure.sql` |
| 20270102012829 | `harden_fiscal_and_fx_guards` | `20270102027000_harden_fiscal_and_fx_guards.sql` |
| 20270102012907 | `party_settlements_and_realized_fx` | `20270102028000_party_settlements_and_realized_fx.sql` |
| 20270102012930 | `enforce_accounting_posting_paths` | `20270102029000_enforce_accounting_posting_paths.sql` |
| 20270102012940 | `block_direct_posted_document_creation` | `20270102030000_block_direct_posted_document_creation.sql` |
| 20270102013005 | `default_return_and_fx_accounts` | `20270102031000_default_return_and_fx_accounts.sql` |
| 20270102013015 | `return_validation_and_returnable_views` | `20270102032000_return_validation_and_returnable_views.sql` |
| 20270102013029 | `lock_party_settlement_path` | `20270102033000_lock_party_settlement_path.sql` |
| 20270102013053 | `default_party_and_payroll_accounts` | `20270102035000_default_party_and_payroll_accounts.sql` |
| 20270102013107 | `validate_accounting_configuration` | `20270102036000_validate_accounting_configuration.sql` |
| 20270102013140 | `payroll_calculation_work_inputs` | `20270102037000_payroll_calculation_work_inputs.sql` |
| 20270102013153 | `fiscal_calendar_and_tax_controls` | `20270102038000_fiscal_calendar_and_tax_controls.sql` |
| 20270102013218 | `opening_and_payroll_posting_guards` | `20270102039000_opening_and_payroll_posting_guards.sql` |
| 20270102013250 | `financial_posting_audit_trail` | `20270102040000_financial_posting_audit_trail.sql` |
| 20270102013333 | `inventory_adjustments_and_transfers` | `20270102041000_inventory_adjustments_and_transfers.sql` |
| 20270102013344 | `default_inventory_adjustment_account` | `20270102042000_default_inventory_adjustment_account.sql` |
| 20270102013405 | `journal_reversal_workflow` | `20270102018000_journal_reversal_workflow.sql`<br>`20270102044000_journal_reversal_workflow.sql` |
| 20270102013411 | `inventory_summary_and_audit` | `20270102045000_inventory_summary_and_audit.sql` |
| 20270102013435 | `production_order_accounting` | `20270102046000_production_order_accounting.sql` |
| 20270102013441 | `production_order_audit` | `20270102047000_production_order_audit.sql` |
| 20270102013507 | `require_stock_movements_on_posting` | `20270102048000_require_stock_movements_on_posting.sql` |
| 20270102013514 | `opening_stock_movement_guard` | `20270102049000_opening_stock_movement_guard.sql` |
| 20270102013528 | `production_bom_templates` | `20270102050000_production_bom_templates.sql` |
| 20270102013534 | `bom_active_product_guard` | `20270102051000_bom_active_product_guard.sql` |
| 20270102013547 | `branch_organization_integrity` | `20270102052000_branch_organization_integrity.sql` |
| 20270102013601 | `party_cash_voucher_control_account_guard` | `20270102053000_party_cash_voucher_control_account_guard.sql` |
| 20270102013612 | `require_costed_inventory_decreases` | `20270102054000_require_costed_inventory_decreases.sql` |
| 20270102013622 | `active_inventory_source_guards` | `20270102055000_active_inventory_source_guards.sql` |
| 20270102013638 | `require_party_settlement_allocations` | `20270102056000_require_party_settlement_allocations.sql` |
| 20270102013703 | `activity_module_catalog` | `20270102058000_activity_module_catalog.sql` |
| 20270102013708 | `services_activity_modules` | `20270102059000_services_activity_modules.sql` |
| 20270102013736 | `correct_party_open_item_balances` | `20270102060000_correct_party_open_item_balances.sql` |
| 20270102013744 | `cash_and_party_ledger_views` | `20270102061000_cash_and_party_ledger_views.sql` |
| 20270102013750 | `filter_ledger_views_to_posted_entries` | `20270102062000_filter_ledger_views_to_posted_entries.sql` |
| 20270102013804 | `cash_voucher_document_numbers` | `20270102063000_cash_voucher_document_numbers.sql` |
| 20270102013815 | `respect_fiscal_year_start_month` | `20270102064000_respect_fiscal_year_start_month.sql` |
| 20270102013828 | `settlement_open_amount_validation` | `20270102065000_settlement_open_amount_validation.sql` |
| 20270102013835 | `return_date_validation` | `20270102066000_return_date_validation.sql` |
| 20270102013851 | `lock_accounting_identity_settings` | `20270102067000_lock_accounting_identity_settings.sql` |
| 20270102013906 | `restore_party_settlement_source_tag` | `20270102068000_restore_party_settlement_source_tag.sql` |
| 20270102013915 | `lock_currency_after_fx_rates` | `20270102069000_lock_currency_after_fx_rates.sql` |
| 20270102013937 | `separate_input_output_tax_accounts` | `20270102070000_separate_input_output_tax_accounts.sql` |
| 20270102013952 | `validate_expense_tax_and_payable_accounts` | `20270102071000_validate_expense_tax_and_payable_accounts.sql` |
| 20270102014001 | `use_supplier_control_leaf_account` | `20270102072000_use_supplier_control_leaf_account.sql` |
| 20270102014008 | `restore_supplier_tax_and_settlement_accounting` | `20270102074000_restore_supplier_tax_and_settlement_accounting.sql` |
| 20270102014036 | `weighted_average_chronology_guard` | `20270102075000_weighted_average_chronology_guard.sql` |
| 20270102014051 | `guard_unallocated_control_account_vouchers` | `20270102076000_guard_unallocated_control_account_vouchers.sql` |
| 20270102014101 | `party_type_control_account_alignment` | `20270102077000_party_type_control_account_alignment.sql` |
| 20270102014117 | `payroll_payment_workflow` | `20270102078000_payroll_payment_workflow.sql` |
| 20270102014153 | `supplier_expense_settlement_allocations` | `20270102080000_supplier_expense_settlement_allocations.sql` |
| 20270102014206 | `cash_allocation_party_and_org_guard` | `20270102081000_cash_allocation_party_and_org_guard.sql` |
| 20270102014211 | `party_type_null_safety` | `20270102082000_party_type_null_safety.sql` |
| 20270102014223 | `active_party_required_for_settlement` | `20270102083000_active_party_required_for_settlement.sql`<br>`20270102084000_active_party_required_for_settlement.sql` |
| 20270102014231 | `expense_allocation_null_safe` | `20270102085000_expense_allocation_null_safe.sql` |
| 20270102014308 | `settlement_allocations_for_opening_balances` | `20270102086000_settlement_allocations_for_opening_balances.sql` |
| 20270102014317 | `harden_cash_allocation_validator_search_path` | `20270102014317_harden_cash_allocation_validator_search_path.sql` |
| 20270102014318 | `generalize_settlement_validation_message` | `20270102087000_generalize_settlement_validation_message.sql` |
| 20270102014400 | `lock_payroll_payment_records` | `20270102088000_lock_payroll_payment_records.sql` |
| 20270102015000 | `restrict_journal_reversal_scope` | `20270102089000_restrict_journal_reversal_scope.sql` |
| 20270102015054 | `my_active_organizations_rpc` | `20270102090000_my_active_organizations_rpc.sql` |
| 20270102015135 | `strict_active_subscription_membership_rpc` | `20270102091000_strict_active_subscription_membership_rpc.sql` |
| 20270102015143 | `tax_configuration_module_access` | `20270102092000_tax_configuration_module_access.sql` |
| 20270102015159 | `exchange_rates_module_access` | `20270102093000_exchange_rates_module_access.sql` |
| 20270102015221 | `fiscal_periods_module_access` | `20270102094000_fiscal_periods_module_access.sql` |
| 20270102015241 | `opening_balances_module_access` | `20270102095000_opening_balances_module_access.sql` |
| 20270102015333 | `opening_balance_batch_numbering` | `20270102096000_opening_balance_batch_numbering.sql` |
| 20270102115437 | `activity_module_rls_enforcement` | `20270102100000_activity_module_rls_enforcement.sql` |
| 20270102115439 | `module_entitlement_security_definer_rpcs` | `20270102101000_module_entitlement_security_definer_rpcs.sql` |
| 20270102115458 | `document_number_module_entitlement` | `20270102102000_document_number_module_entitlement.sql` |
| 20270102115549 | `settings_and_document_sequence_module_access` | `20270102103000_settings_and_document_sequence_module_access.sql` |
| 20270102115717 | `organization_activity_change_requests` | `20270102104000_organization_activity_change_requests.sql` |
| 20270102115920 | `fix_financial_report_posted_date_filters` | `20270102105000_fix_financial_report_posted_date_filters.sql` |
| 20270102115937 | `audit_platform_organization_status_changes` | `20270102106000_audit_platform_organization_status_changes.sql` |
| 20270102115947 | `net_trial_balance_opening_and_closing_balances` | `20270102107000_net_trial_balance_opening_and_closing_balances.sql` |
| 20270102120004 | `organization_multi_activity_addition_foundation` | `20270102120004_organization_multi_activity_addition_foundation.sql` |
| 20270102120157 | `integrate_approved_secondary_activities` | `20270102108000_integrate_approved_secondary_activities.sql` |
| 20270102120256 | `allow_all_members_to_read_organization_activities` | `20270102109000_allow_all_members_to_read_organization_activities.sql` |
| 20270102120309 | `fix_activity_addition_audit_log_columns` | `20270102110000_fix_activity_addition_audit_log_columns.sql` |
| 20270102120407 | `organization_multi_activity_foundation` | `20270102099000_organization_multi_activity_foundation.sql` |
| 20270102120431 | `require_valid_subscription_for_activity_approval` | `20270102121000_require_valid_subscription_for_activity_approval.sql` |
| 20270102120447 | `require_active_primary_activity_for_module_access` | `20270102122000_require_active_primary_activity_for_module_access.sql` |
| 20270102120637 | `prevent_primary_secondary_activity_conflicts` | `20270102123000_prevent_primary_secondary_activity_conflicts.sql` |
| 20270102120646 | `fix_activity_upsert_target_reference` | `20270102124000_fix_activity_upsert_target_reference.sql` |
| 20270102121542 | `activity_scoped_master_data` | `20270102106000_activity_scoped_master_data.sql` |
| 20270102121716 | `provision_and_switch_activity_accounting` | `20270102107000_provision_and_switch_activity_accounting.sql` |
| 20270102121749 | `fix_activity_accounting_setup_clone_mapping` | `20270102108000_fix_activity_accounting_setup_clone_mapping.sql` |
| 20270102122223 | `enforce_activity_scope_for_documents_and_lines` | `20270102109000_enforce_activity_scope_for_documents_and_lines.sql` |
| 20270102122430 | `scope_accounting_rpc_settings_and_periods` | `20270102113000_scope_accounting_rpcs_to_activity.sql` |
| 20270102122622 | `activity_default_branches_and_org_initialization` | `20270102110000_activity_default_branches_and_resources.sql` |
| 20270102122637 | `cash_account_branch_initialization_order_fix` | `20270102111000_cash_account_branch_initialization_order_fix.sql` |
| 20270102122722 | `provision_default_resources_for_each_activity` | `20270102112000_provision_default_resources_for_each_activity.sql` |
| 20270102123018 | `scope_cash_transfer_to_selected_activity` | `20270102116000_enforce_selected_activity_for_cash_transfer.sql` |
| 20270102123102 | `enforce_activity_isolation_complete` | `20270102134000_enforce_activity_isolation_complete.sql` |
| 20270102123144 | `sync_activity_contexts_after_approved_change` | `20270102134010_sync_activity_contexts_after_change.sql` |
| 20270102123211 | `scope_boms_and_opening_balance_lines_by_activity` | `20270102115000_scope_boms_and_opening_balance_lines_by_activity.sql` |
| 20270102123334 | `enforce_selected_activity_for_cash_transfer` | `20270102116000_enforce_selected_activity_for_cash_transfer.sql` |
| 20270102123357 | `guard_all_branch_records_by_activity` | `20270102134020_guard_all_branch_records_by_activity.sql` |
| 20270102123630 | `scope_fiscal_status_and_document_sequences` | `20270102117000_scope_fiscal_status_and_document_sequences.sql` |
| 20270102123653 | `scope_exchange_rates_per_activity` | `20270102134030_scope_exchange_rates_per_activity.sql` |
| 20270102123905 | `scope_opening_balance_posting_to_activity` | `20270102134040_scope_opening_balance_posting_to_activity.sql` |
| 20270102123959 | `guard_inventory_transfer_activity_references` | `20270102134100_guard_inventory_transfer_activity_references.sql` |
| 20270102124002 | `prevent_conflicting_activity_approvals` | `20270102118000_prevent_conflicting_activity_approvals.sql` |
| 20270102124012 | `activity_reference_integrity_and_cash_balances` | `20270102124000_activity_reference_integrity_and_cash_balances.sql` |
| 20270102124034 | `guard_production_order_activity_references` | `20270102134110_guard_production_order_activity_references.sql` |
| 20270102124119 | `guard_document_and_journal_line_activity_references` | `20270102134120_guard_document_and_journal_line_activity.sql` |
| 20270102124128 | `activity_master_reference_integrity` | `20270102124100_activity_master_reference_integrity.sql` |
| 20270102124132 | `guard_opening_and_bom_line_activity_references` | `20270102134130_guard_opening_and_bom_line_activity.sql` |
| 20270102124202 | `restrict_activity_trigger_function_execution` | `20270102124200_restrict_activity_trigger_function_execution.sql` |
| 20270102124206 | `clone_currency_rates_for_added_activities` | `20270102119000_clone_currency_rates_for_added_activities.sql` |
| 20270102124223 | `scope_default_account_lookups_to_activity` | `20270102134140_scope_default_account_lookups_to_activity.sql` |
| 20270102124256 | `harden_activity_reference_helper` | `20270102124300_harden_activity_reference_helper.sql` |
| 20270102124343 | `allow_trusted_org_initialization_with_activity_scope` | `20270102200000_allow_trusted_org_initialization_with_activity_scope.sql` |
| 20270102124606 | `activity_reference_write_guards` | `20270102124400_activity_reference_write_guards.sql` |
| 20270102124624 | `scope_party_open_items_settings_to_activity` | `20270102210000_scope_party_open_items_settings_to_activity.sql` |
| 20270102124737 | `include_all_activity_documents_in_period_closure` | `20270102220000_include_all_activity_documents_in_period_closure.sql` |
| 20270102124756 | `consolidated_activity_financial_reports` | `20270102124500_consolidated_activity_financial_reports.sql` |
| 20270102125034 | `remove_duplicate_activity_child_guards` | `20270102230000_remove_duplicate_activity_child_guards.sql` |
| 20270102125137 | `correct_consolidated_trial_balance_netting` | `20270102124600_correct_consolidated_trial_balance_netting.sql` |
| 20270102125150 | `consolidate_activity_reference_guards` | `20270102240000_consolidate_activity_reference_guards.sql` |
| 20270102125236 | `allow_primary_branch_during_org_initialization` | `20270102250000_allow_primary_branch_during_org_initialization.sql` |
| 20270102125351 | `activity_branch_query_indexes` | `20270102124700_activity_branch_query_indexes.sql` |
| 20270102125354 | `support_trusted_primary_activity_initialization` | `20270102260000_support_trusted_primary_activity_initialization.sql` |
| 20270102125411 | `allow_primary_activity_account_reference_during_setup` | **لا يوجد ملف مطابق** |
| 20270102125543 | `grant_activity_reference_helpers_to_service_role` | `20270102270000_grant_activity_reference_helpers_to_service_role.sql` |
| 20270102132417 | `close_activity_reference_guard_gaps` | `20270102125000_close_activity_reference_guard_gaps.sql` |
| 20270102132418 | `restrict_subscription_helper_and_branch_scope` | `20270102125100_restrict_subscription_helper_and_branch_scope.sql` |
| 20270102132420 | `include_historical_activities_in_consolidated_reports` | `20270102125200_include_historical_activities_in_consolidated_reports.sql` |
| 20270102132422 | `include_archived_activity_history_in_reports` | `20270102125300_include_archived_activity_history_in_reports.sql` |
| 20270102132424 | `document_sequence_branch_activity_guard` | `20270102280000_document_sequence_branch_activity_guard.sql` |
| 20270102132425 | `revoke_direct_activity_clone_rpc` | `20270102281000_revoke_direct_activity_clone_rpc.sql` |
| 20270102132427 | `disable_unused_public_application_rpc` | `20270102282000_disable_unused_public_application_rpc.sql` |
| 20270102132514 | `preserve_main_branch_per_activity` | `20270102283000_preserve_main_branch_per_activity.sql` |
| 20270102133037 | `activity_isolation_review_hardening` | `20270102133037_activity_isolation_review_hardening.sql` |
| 20270102133116 | `require_inventory_movement_source` | `20270102133116_require_inventory_movement_source.sql` |
| 20270102133158 | `make_inventory_movements_system_generated` | `20270102133158_make_inventory_movements_system_generated.sql` |
| 20270102134313 | `enforce_selected_activity_on_all_posting_rpcs` | `20270102135000_enforce_selected_activity_on_all_posting_rpcs.sql` |
| 20270102135744 | `ensure_main_branch_for_added_activity` | `20270102150000_ensure_main_branch_for_added_activity.sql` |
| 20270102140006 | `enforce_cash_transaction_account_branch_match` | `20270102151000_enforce_cash_transaction_account_branch_match.sql` |
| 20270102140429 | `enforce_opening_balance_line_branch_references` | `20270102152000_enforce_opening_balance_line_branch_references.sql` |
| 20270102140734 | `include_current_year_earnings_in_balance_sheets` | `20270102153000_include_current_year_earnings_in_balance_sheets.sql` |

## Repository files whose names differ from the applied migration name

These are source files whose SQL is represented by one or more applied database migrations under a different name, or whose work was combined into a later applied migration. They must not be replayed as independent migrations without reviewing their SQL and dependencies.

- `20270102105000_activity_context_and_branch_scope.sql`
- `20270102106000_enforced_activity_rls.sql`
- `20270102107000_activity_child_record_rls.sql`
- `20270102108000_activity_document_line_integrity.sql`
- `20270102110000_activity_default_branches_and_resources.sql`
- `20270102113000_scope_accounting_rpcs_to_activity.sql`
- `20270102134010_sync_activity_contexts_after_change.sql`
- `20270102134120_guard_document_and_journal_line_activity.sql`
- `20270102134130_guard_opening_and_bom_line_activity.sql`

Specific known relationships:
- `20270102105000_activity_context_and_branch_scope.sql`: its live schema work is represented across the organization multi-activity foundation, activity-context synchronization, branch/activity validation and later module-scope migrations.
- `20270102106000_enforced_activity_rls.sql`, `20270102107000_activity_child_record_rls.sql`, and `20270102108000_activity_document_line_integrity.sql`: combined and applied through `enforce_activity_isolation_complete`, with later document-line and child-record guard migrations.
- `20270102110000_activity_default_branches_and_resources.sql`: represented by `activity_default_branches_and_org_initialization`.
- `20270102113000_scope_accounting_rpcs_to_activity.sql`: represented by `scope_accounting_rpc_settings_and_periods`.
- `20270102134010_sync_activity_contexts_after_change.sql`: represented by `sync_activity_contexts_after_approved_change`.
- `20270102134120_guard_document_and_journal_line_activity.sql`: represented by `guard_document_and_journal_line_activity_references`.
- `20270102134130_guard_opening_and_bom_line_activity.sql`: represented by `guard_opening_and_bom_line_activity_references`.
- The database-only migration `allow_primary_activity_account_reference_during_setup` has no exact source file in the repository. Its bootstrap exception was subsequently superseded by the stricter authenticated/member/activity checks in the current reference helper. Preserve this as a historical database record; do not replay it.

## Duplicate repository version identifiers

Supabase CLI migration versions must be unique. The repository currently has these collisions:

| Version | Files sharing this version |
|---|---|
| 20270102105000 | `20270102105000_activity_context_and_branch_scope.sql`<br>`20270102105000_fix_financial_report_posted_date_filters.sql` |
| 20270102106000 | `20270102106000_activity_scoped_master_data.sql`<br>`20270102106000_audit_platform_organization_status_changes.sql`<br>`20270102106000_enforced_activity_rls.sql` |
| 20270102107000 | `20270102107000_activity_child_record_rls.sql`<br>`20270102107000_net_trial_balance_opening_and_closing_balances.sql`<br>`20270102107000_provision_and_switch_activity_accounting.sql` |
| 20270102108000 | `20270102108000_activity_document_line_integrity.sql`<br>`20270102108000_fix_activity_accounting_setup_clone_mapping.sql`<br>`20270102108000_integrate_approved_secondary_activities.sql` |
| 20270102109000 | `20270102109000_allow_all_members_to_read_organization_activities.sql`<br>`20270102109000_enforce_activity_scope_for_documents_and_lines.sql` |
| 20270102110000 | `20270102110000_activity_default_branches_and_resources.sql`<br>`20270102110000_fix_activity_addition_audit_log_columns.sql` |
| 20270102124000 | `20270102124000_activity_reference_integrity_and_cash_balances.sql`<br>`20270102124000_fix_activity_upsert_target_reference.sql` |

There are **7 duplicate version groups**. This repository folder is therefore **not safe for a blind `supabase db push` / `migration up`** until the historical files are normalized. Do not run those commands against production. The current workflow is using the Supabase migration API, and the crosswalk above records the actual applied database versions.

## Duplicate migration names

- `journal_reversal_workflow` appears in two source files and in two applied database history entries. They are sequential migrations, not a reason to replay either.
- `active_party_required_for_settlement` appears in two source files but only one applied history entry. The later file is a source revision; later migrations have further replaced the posting function. Do not replay either historical file.

## Reconciliations registered in Supabase during this pass

The following source migrations were applied through the Supabase migration API after verifying that their changes were already live or were safe idempotent hardening operations:

- `close_activity_reference_guard_gaps`
- `restrict_subscription_helper_and_branch_scope`
- `include_historical_activities_in_consolidated_reports`
- `include_archived_activity_history_in_reports`
- `document_sequence_branch_activity_guard`
- `revoke_direct_activity_clone_rpc`
- `disable_unused_public_application_rpc`
- `preserve_main_branch_per_activity`
- `ensure_main_branch_for_added_activity`
- `enforce_cash_transaction_account_branch_match`
- `enforce_opening_balance_line_branch_references`
- `include_current_year_earnings_in_balance_sheets`

The public organization-application RPC had no frontend caller and was already non-executable by `anon` and `authenticated`; the recorded migration keeps those direct grants revoked.

## Safety rule

Never replay a historical migration solely to make its filename match. Use this crosswalk for audit and continue with new, uniquely named migrations. A separate controlled repository normalization is still required before using the Supabase CLI migration runner.

# An alert, not a spending cap. The rehearsal skips it: the emulator does not
# cover AWS Budgets. Cost allocation tag "Project" must be activated in
# Billing for the tag filter to match spend.
resource "aws_budgets_budget" "main" {
  count = var.use_emulator ? 0 : 1

  name         = "bedrock-budget"
  budget_type  = "COST"
  limit_amount = "20"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  cost_filter {
    name   = "TagKeyValue"
    values = ["user:Project$barakat-2026-capstone"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_email]
  }
}

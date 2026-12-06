# Cost tripwire for the whole subscription, so noticing an unexpected bill does not
# depend on remembering to look. Budgets are free and purely advisory -- Azure does
# not stop anything when one is exceeded, it only notifies.
#
# $5 against a <$10/month ceiling: low enough to fire well before anything matters,
# high enough that it will not false-alarm on the fractions of a cent this stack
# actually costs today (~$0.0015 across Aug-Oct 2026).
resource "azurerm_consumption_budget_subscription" "bengle" {
  name            = "budget-bengle"
  subscription_id = "/subscriptions/${var.subscription_id}"

  amount     = 5
  time_grain = "Monthly"

  time_period {
    # Must be the first of a month, and for a new budget cannot be more than three
    # months in the past. Monthly grain means this is the anchor, not a one-off window.
    start_date = "2026-12-01T00:00:00Z"
    end_date   = "2031-12-01T00:00:00Z"
  }

  # Two actual-spend thresholds and one forecast. The forecast notification is the
  # genuinely useful one: it fires on Azure's projection of where the month will land,
  # so a runaway is caught partway through rather than after the money is spent.
  notification {
    enabled        = true
    threshold      = 50
    operator       = "GreaterThan"
    threshold_type = "Actual"
    contact_emails = var.budget_contact_emails
  }

  notification {
    enabled        = true
    threshold      = 80
    operator       = "GreaterThan"
    threshold_type = "Actual"
    contact_emails = var.budget_contact_emails
  }

  notification {
    enabled        = true
    threshold      = 100
    operator       = "GreaterThan"
    threshold_type = "Forecasted"
    contact_emails = var.budget_contact_emails
  }
}

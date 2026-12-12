# Week 4/7 Properties table. On-demand billing, so an idle table costs nothing.
resource "aws_dynamodb_table" "properties" {
  name         = "Properties"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "L_ListingID"

  attribute {
    name = "L_ListingID"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
}

# Seed it with the approved sample listings. Values stay strings so the API
# returns the same JSON as the CSV version did.
locals {
  sample_rows = csvdecode(file("${path.module}/../../propertylite/rets_property_sample.csv"))
}

resource "aws_dynamodb_table_item" "sample" {
  for_each   = { for row in local.sample_rows : row.L_ListingID => row }
  table_name = aws_dynamodb_table.properties.name
  hash_key   = aws_dynamodb_table.properties.hash_key
  item       = jsonencode({ for k, v in each.value : k => { S = v } })
}

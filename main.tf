##############################################################################

# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc

##############################################################################

# Create a VPC

resource "aws_vpc" "project" {

  cidr_block           = "172.32.0.0/16"

  enable_dns_hostnames = true



  tags = {

    Name = var.tag-name

  }

}



# Query the VPC information

data "aws_vpc" "project" {

  id = aws_vpc.project.id

}



# Get all AZs in a VPC

data "aws_availability_zones" "available" {

  state = "available"

}



# Print out a list of Availability Zones

output "list-of-azs" {

  description = "List of AZs"

  value       = data.aws_availability_zones.available.names

}



# Create security group

# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group

resource "aws_security_group" "allow_http" {

  name        = "allow_http"

  description = "Allow http inbound traffic and all outbound traffic"

  vpc_id      = aws_vpc.project.id



  tags = {

    proto = "http"

    Name  = var.tag-name

  }

}



# HTTP ingress rule - port 80

resource "aws_vpc_security_group_ingress_rule" "allow_http_ipv4" {

  security_group_id = aws_security_group.allow_http.id

  cidr_ipv4         = "0.0.0.0/0"

  from_port         = 80

  ip_protocol       = "tcp"

  to_port           = 80

}



# SSH ingress rule - port 22

resource "aws_vpc_security_group_ingress_rule" "allow_ssh_ipv4" {

  security_group_id = aws_security_group.allow_http.id

  cidr_ipv4         = "0.0.0.0/0"

  from_port         = 22

  ip_protocol       = "tcp"

  to_port           = 22

}

# Egress - allow all outbound traffic

resource "aws_vpc_security_group_egress_rule" "allow_all_traffic_ipv4" {

  security_group_id = aws_security_group.allow_http.id

  cidr_ipv4         = "0.0.0.0/0"

  ip_protocol       = "-1"

}

# Create VPC DHCP options -- public DNS provided by Amazon

# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_dhcp_options

resource "aws_vpc_dhcp_options" "project" {

  domain_name         = "${var.region}.compute.internal"

  domain_name_servers = ["AmazonProvidedDNS"]



  tags = {

    Name = var.tag-name

  }

}



# Associate DHCP options with our VPC

resource "aws_vpc_dhcp_options_association" "dns_resolver" {

  vpc_id          = aws_vpc.project.id

  dhcp_options_id = aws_vpc_dhcp_options.project.id

}



# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/internet_gateway

resource "aws_internet_gateway" "gw" {

  vpc_id = aws_vpc.project.id



  tags = {

    Name = var.tag-name

  }

}



# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table

resource "aws_route_table" "example" {

  depends_on = [aws_vpc.project]

  vpc_id     = aws_vpc.project.id



  route {

    cidr_block = "0.0.0.0/0"

    gateway_id = aws_internet_gateway.gw.id

  }



  tags = {

    Name = var.tag-name

  }

}



# Associate the route table to each subnet

# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table_association

resource "aws_route_table_association" "subnets" {

  count          = var.number-of-azs

  subnet_id      = aws_subnet.private[count.index].id

  route_table_id = aws_route_table.example.id

}



# main route table for the VPC

# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/main_route_table_association

resource "aws_main_route_table_association" "a" {

  vpc_id         = aws_vpc.project.id

  route_table_id = aws_route_table.example.id

}



##############################################################################

# IAM - Instance Profile, Role, and Policies

# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_instance_profile

##############################################################################

# 1. The Role itself with the Trust Policy for Lambda
resource "aws_iam_role" "iam_for_lambda" {
  name               = "iam_for_lambda"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })
}

# 2. Attach S3 Full Access[cite: 8]
resource "aws_iam_role_policy" "lambda_s3_policy" {
  name = "s3_fullaccess_lambda_policy"
  role = aws_iam_role.iam_for_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action   = ["s3:*"]
      Effect   = "Allow"
      Resource = "*"
    }]
  })
}

# 3. Attach DynamoDB Full Access (Required for the Autograder)[cite: 8, 17]
resource "aws_iam_role_policy" "lambda_dynamo_policy" {
  name = "dynamodb_fullaccess_lambda_policy"
  role = aws_iam_role.iam_for_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action   = ["dynamodb:*"]
      Effect   = "Allow"
      Resource = "*"
    }]
  })
}

# 4. Attach Logging Permissions (So you can see errors in CloudWatch)[cite: 7]
resource "aws_iam_role_policy" "lambda_logging_policy" {
  name = "lambda_logging_policy"
  role = aws_iam_role.iam_for_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
      Effect   = "Allow"
      Resource = "arn:aws:logs:*:*:*"
    }]
  })
}

# 5. Attach Lambda SQS and SNS Policies
resource "aws_iam_role_policy" "lambda_sqs_policy" {
  name = "sqs_fullaccess_lambda_policy"
  role = aws_iam_role.iam_for_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{ Action = ["sqs:*"], Effect = "Allow", Resource = "*" }]
  })
}

resource "aws_iam_role_policy" "lambda_sns_policy" {
  name = "sns_fullaccess_lambda_policy"
  role = aws_iam_role.iam_for_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{ Action = ["sns:*"], Effect = "Allow", Resource = "*" }]
  })
}

##############################################################################

# Subnets - one per AZ

# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/subnet

##############################################################################

resource "aws_subnet" "private" {

  depends_on              = [aws_vpc.project]

  count                   = var.number-of-azs

  availability_zone       = data.aws_availability_zones.available.names[count.index]

  vpc_id                  = data.aws_vpc.project.id

  map_public_ip_on_launch = true

  cidr_block              = cidrsubnet(data.aws_vpc.project.cidr_block, 4, count.index + 3)



  tags = {

    Name = var.tag-name

    Type = "private"

    Zone = data.aws_availability_zones.available.names[count.index]

  }

}



# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/subnets

data "aws_subnets" "public" {

  filter {

    name   = "vpc-id"

    values = [data.aws_vpc.project.id]

  }

}



output "aws_subnets" {
  value = aws_subnet.private[*].id
}

##############################################################################

# S3 Buckets

# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket

##############################################################################

resource "aws_s3_bucket" "raw-bucket" {

  bucket        = var.raw-s3-bucket

  force_destroy = true

}



resource "aws_s3_bucket" "finished-bucket" {

  bucket        = var.finished-s3-bucket

  force_destroy = true

}



resource "aws_s3_bucket_public_access_block" "allow_access_from_another_account-raw" {

  bucket     = aws_s3_bucket.raw-bucket.id

  depends_on = [data.aws_iam_policy_document.allow_access_from_another_account-raw]



  block_public_acls       = true

  block_public_policy     = false

  ignore_public_acls      = true

  restrict_public_buckets = false

}



resource "aws_s3_bucket_public_access_block" "allow_access_from_another_account-finished" {

  bucket     = aws_s3_bucket.finished-bucket.id

  depends_on = [data.aws_iam_policy_document.allow_access_from_another_account-finished]



  block_public_acls       = true

  block_public_policy     = false

  ignore_public_acls      = true

  restrict_public_buckets = false

}



resource "aws_s3_bucket_policy" "allow_access_from_another_account-raw" {

  depends_on = [aws_s3_bucket_public_access_block.allow_access_from_another_account-raw]

  bucket     = aws_s3_bucket.raw-bucket.id

  policy     = data.aws_iam_policy_document.allow_access_from_another_account-raw.json

}



resource "aws_s3_bucket_policy" "allow_access_from_another_account-finished" {

  depends_on = [aws_s3_bucket_public_access_block.allow_access_from_another_account-finished]

  bucket     = aws_s3_bucket.finished-bucket.id

  policy     = data.aws_iam_policy_document.allow_access_from_another_account-finished.json

}



data "aws_iam_policy_document" "allow_access_from_another_account-raw" {

  statement {

    principals {

      type        = "AWS"

      identifiers = ["*"]

    }



    actions = ["s3:*"]



    resources = [

      aws_s3_bucket.raw-bucket.arn,

      "${aws_s3_bucket.raw-bucket.arn}/*",

    ]

  }

}



data "aws_iam_policy_document" "allow_access_from_another_account-finished" {

  statement {

    principals {

      type        = "AWS"

      identifiers = ["*"]

    }



    actions = ["s3:*"]



    resources = [

      aws_s3_bucket.finished-bucket.arn,

      "${aws_s3_bucket.finished-bucket.arn}/*",

    ]

  }

}



##############################################################################

# SQS Queue

# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sqs_queue

##############################################################################

resource "aws_sqs_queue" "coursera_queue" {

  name                       = var.sqs-name

  delay_seconds              = 90

  message_retention_seconds  = 86400

  receive_wait_time_seconds  = 10

  visibility_timeout_seconds = 180



  tags = {

    Name = var.tag-name

  }

}



##############################################################################

# SNS Topic

# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic

##############################################################################

resource "aws_sns_topic" "user_updates" {

  name = var.user-sns-topic



  tags = {

    Name = var.tag-name

  }

}

# DynamoDB Table
# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/dynamodb_table
resource "aws_dynamodb_table" "coursera-dynamodb-table" {
  name           = var.dynamodb-name  # This uses "company" from your tfvars
  billing_mode   = "PROVISIONED"
  read_capacity  = 20
  write_capacity = 20
  hash_key       = "RecordNumber"

  attribute {
    name = "RecordNumber"
    type = "S"
  }

  tags = {
    Name        = var.tag-name
    Environment = "production"
  }
}

##############################################################################
# Insert a sample record
# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/dynamodb_table_item
##############################################################################

resource "aws_dynamodb_table_item" "insert-sample-record" {
  depends_on = [aws_dynamodb_table.coursera-dynamodb-table]
  table_name = aws_dynamodb_table.coursera-dynamodb-table.name
  hash_key   = "RecordNumber"

  item = <<ITEM
{
  "RecordNumber": {"S": "000-000-000"},
  "CustomerName": {"S": "Test User"},
  "Status": {"N": "0"}
}
ITEM
}

# The Lambda Function
resource "aws_lambda_function" "func" {
  filename      = "lambda_function.zip" 
  function_name = "process_s3_upload"
  role          = aws_iam_role.iam_for_lambda.arn
  handler       = "lambda_function.lambda_handler"
  runtime       = "python3.10" # Critical for autograder[cite: 8]

  environment {
    variables = {
      TABLE_NAME      = var.dynamodb-name
      FINISHED_BUCKET = var.finished-s3-bucket
    }
  }
}

# Permission for S3 to wake up Lambda
resource "aws_lambda_permission" "allow_bucket" {
  statement_id  = "AllowExecutionFromS3Bucket"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.func.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.raw-bucket.arn
}

# The Trigger: link the Raw Bucket to the Lambda
resource "aws_s3_bucket_notification" "bucket_notification" {
  bucket = aws_s3_bucket.raw-bucket.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.func.arn
    events              = ["s3:ObjectCreated:*"]
  }

  depends_on = [aws_lambda_permission.allow_bucket]
}
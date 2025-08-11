#############################
# Random suffix for unique S3 bucket
#############################

resource "random_id" "suffix" {
byte_length = 4
}


#############################
# S3 bucket for Lambda code ZIP
#############################

resource "aws_s3_bucket" "lambda_bucket" {
bucket = "aurora-snapshot-lambda-code-${random_id.suffix.hex}"
force_destroy = true
}

resource "aws_s3_bucket_object" "lambda_zip" {
bucket = aws_s3_bucket.lambda_bucket.id
key = "lambda_function_payload.zip"
source = "lambda_function_payload.zip"
etag = filemd5("lambda_function_payload.zip")
}


#############################
# Secrets Manager for DB creds
#############################


resource "aws_secretsmanager_secret" "pg_secret" {
name = "aurora-pg-proddb-creds-v-1"
}
resource "aws_secretsmanager_secret_version" "pg_secret_version" {
secret_id = aws_secretsmanager_secret.pg_secret.id
secret_string = jsonencode({
username = var.db_user
password = var.db_password
host = "pg-devdb.cluster-c3ucy8emokwu.ap-south-1.rds.amazonaws.com"
port = var.db_port
dbname = var.db_name
})
}


#############################
# IAM Role & Policy for Lambda
#############################

resource "aws_iam_role" "lambda_role" {
name = "aurora-snapshot-lambda-role"
assume_role_policy = jsonencode({
Version = "2012-10-17",
Statement = [{
Action = "sts:AssumeRole",
Effect = "Allow",
Principal = {
Service = "lambda.amazonaws.com"
}
}]
})
}


resource "aws_iam_policy" "lambda_policy" {
  name = "aurora-snapshot-lambda-policy"

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "secretsmanager:GetSecretValue",
          "ses:SendRawEmail",
          "ses:SendEmail",
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "s3:GetObject"
        ],
        Resource = "*"
      },
      {
        Effect = "Allow",
        Action = [
          "ec2:CreateNetworkInterface",
          "ec2:DescribeNetworkInterfaces",
          "ec2:DeleteNetworkInterface"
        ],
        Resource = "*"
      }
    ]
  })
}


resource "aws_iam_role_policy_attachment" "attach_policy" {
role = aws_iam_role.lambda_role.name
policy_arn = aws_iam_policy.lambda_policy.arn
}


#############################
# Lambda Function — VPC ready
#############################

resource "aws_lambda_function" "snapshot_email_lambda" {
function_name = "aurora-snapshot-email-lambda"
s3_bucket = aws_s3_bucket.lambda_bucket.id
s3_key = aws_s3_bucket_object.lambda_zip.key
handler = "lambda_function.lambda_handler"
runtime = "python3.12"
role = aws_iam_role.lambda_role.arn
timeout = 180
environment {
variables = {
DB_SECRET_NAME = aws_secretsmanager_secret.pg_secret.name
SENDER_EMAIL = "sanjay_guptaa@hotmail.com" #Replace with your SES verified sender
RECIPIENT_EMAILS = "sanjaik186@gmail.com" #Replace with your stakeholders
MY_AWS_REGION = var.region
}
}

# Attach VPC config so Lambda can reach Aurora

vpc_config {
subnet_ids = ["subnet-07226c978b26fbdd7", "subnet-061dbf645657d9f71"] #Replace with your Aurora private subnets
security_group_ids = ["sg-0a42824cbb14cab6a"] # SG must allow outbound to Aurora + NAT for SES
}
}


#############################
# EventBridge rule — runs daily at 8 PM UTC
#############################

resource "aws_cloudwatch_event_rule" "daily_trigger" {
name = "daily-aurora-snapshot-email"
schedule_expression = "cron(15 09 * * ? *)" # 8 PM UTC
}


resource "aws_cloudwatch_event_target" "lambda_target" {
rule = aws_cloudwatch_event_rule.daily_trigger.name
target_id = "lambda"
arn = aws_lambda_function.snapshot_email_lambda.arn
}


resource "aws_lambda_permission" "allow_eventbridge" {
statement_id = "AllowExecutionFromEventBridge"
action = "lambda:InvokeFunction"
function_name = aws_lambda_function.snapshot_email_lambda.function_name
principal = "events.amazonaws.com"
source_arn = aws_cloudwatch_event_rule.daily_trigger.arn
}
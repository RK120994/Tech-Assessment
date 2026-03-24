provider "aws" {
  region  = "af-south-1"
  profile = "default"
}

# -------------------
# VPC
# -------------------
resource "aws_vpc" "main" {
  cidr_block = "10.0.0.0/16"
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
}

# -------------------
# Subnets
# -------------------
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  map_public_ip_on_launch = true
}

resource "aws_subnet" "private" {
  vpc_id     = aws_vpc.main.id
  cidr_block = "10.0.2.0/24"
}

resource "aws_subnet" "isolated" {
  vpc_id     = aws_vpc.main.id
  cidr_block = "10.0.3.0/24"
}

# -------------------
# NAT Gateway
# -------------------
resource "aws_eip" "nat" {}

resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id
}

# -------------------
# Route Tables
# -------------------
resource "aws_route_table" "public_rt" {
  vpc_id = aws_vpc.main.id
}

resource "aws_route" "internet_access" {
  route_table_id         = aws_route_table.public_rt.id
  gateway_id             = aws_internet_gateway.igw.id
  destination_cidr_block = "0.0.0.0/0"
}

resource "aws_route_table_association" "public_assoc" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public_rt.id
}

resource "aws_route_table" "private_rt" {
  vpc_id = aws_vpc.main.id
}

resource "aws_route" "nat_access" {
  route_table_id         = aws_route_table.private_rt.id
  nat_gateway_id         = aws_nat_gateway.nat.id
  destination_cidr_block = "0.0.0.0/0"
}

resource "aws_route_table_association" "private_assoc" {
  subnet_id      = aws_subnet.private.id
  route_table_id = aws_route_table.private_rt.id
}

# Isolated subnet has NO route to internet

# -------------------
# IAM Role for Lambda
# -------------------
resource "aws_iam_role" "lambda_role" {
  name = "lambda-role"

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

resource "aws_iam_role_policy_attachment" "basic" {
  role       = aws_iam_role.lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# -------------------
# S3 Bucket (Secure)
# -------------------
resource "aws_s3_bucket" "secure" {
  bucket = "rk-secure-bucket-12345"
}

resource "aws_s3_bucket_server_side_encryption_configuration" "enc" {
  bucket = aws_s3_bucket.secure.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "block" {
  bucket = aws_s3_bucket.secure.id

  block_public_acls   = true
  block_public_policy = true
  restrict_public_buckets = true
}
# -------------------
# VPC Endpoint for S3
# -------------------
resource "aws_vpc_endpoint" "s3" {
  vpc_id       = aws_vpc.main.id
  service_name = "com.amazonaws.af-south-1.s3"
}

# -------------------
# Lambda ZIP
# -------------------
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/lambda/index.py"
  output_path = "${path.module}/lambda.zip"
}

# -------------------
# Private Lambda
# -------------------
resource "aws_lambda_function" "private_lambda" {
  function_name = "private-lambda"

  role    = aws_iam_role.lambda_role.arn
  handler = "index.handler"
  runtime = "python3.9"

  filename = data.archive_file.lambda_zip.output_path

  vpc_config {
    subnet_ids = [aws_subnet.private.id]
  }
}

# -------------------
# Isolated Lambda
# -------------------
resource "aws_lambda_function" "isolated_lambda" {
  function_name = "isolated-lambda"

  role    = aws_iam_role.lambda_role.arn
  handler = "index.handler"
  runtime = "python3.9"

  filename = data.archive_file.lambda_zip.output_path

  vpc_config {
    subnet_ids = [aws_subnet.isolated.id]
  }
}

# -------------------
# Public API Gateway
# -------------------
resource "aws_apigatewayv2_api" "public_api" {
  name          = "public-api"
  protocol_type = "HTTP"
}

# -------------------
# Private API Gateway
# -------------------
resource "aws_api_gateway_rest_api" "private_api" {
  name = "private-api"

  endpoint_configuration {
    types = ["PRIVATE"]
  }
}
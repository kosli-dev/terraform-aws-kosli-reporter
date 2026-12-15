module "reporter_lambda" {
  source  = "terraform-aws-modules/lambda/aws"
  version = "8.13.4"

  attach_policy_json = true
  policy_json        = var.create_role ? data.aws_iam_policy_document.combined[0].json : null

  function_name = var.name
  description   = var.lambda_description
  handler       = "main.lambda_handler"
  runtime       = "python3.14"

  role_name                 = var.create_role ? var.name : null
  role_permissions_boundary = var.role_permissions_boundary
  role_path                 = var.role_path
  timeout                   = var.lambda_timeout
  memory_size               = var.lambda_memory_size
  create_package            = true
  ignore_source_code_hash   = var.ignore_source_code_hash
  publish                   = true
  create_role               = var.create_role
  lambda_role               = var.create_role ? "" : var.role_arn

  layers = [
    local.kosli_cli_layer_arn
  ]

  source_path = [
    {
      path = "${path.module}/deployment/reporter-lambda-src/main.py"
      commands = [
        ":zip"
      ]
    }
  ]

  environment_variables = merge(var.extra_environment_variables, {
    KOSLI_COMMANDS = join(";", local.kosli_commands)
    KOSLI_HOST     = var.kosli_host
    KOSLI_ORG      = var.kosli_org
    },
    local.use_secrets_manager ? { KOSLI_API_TOKEN_SECRET_ARN = var.kosli_api_token_secret_arn } : { KOSLI_API_TOKEN_SSM_PARAMETER_ARN = local.kosli_api_token_ssm_parameter_arn }
  )

  vpc_subnet_ids         = length(var.vpc_subnet_ids) > 0 ? var.vpc_subnet_ids : null
  vpc_security_group_ids = length(var.vpc_security_group_ids) > 0 ? var.vpc_security_group_ids : null
  attach_network_policy  = length(var.vpc_subnet_ids) > 0 && length(var.vpc_security_group_ids) > 0

  allowed_triggers = local.allowed_triggers_combined

  cloudwatch_logs_retention_in_days = var.cloudwatch_logs_retention_in_days

  tags = var.tags
}

data "http" "cli_to_layer_mapping" {
  url = "https://lambda-layer-mapping-ccc19615fd6c05ace42e71c551995458dbdb1be7.s3.eu-central-1.amazonaws.com/lambda_layer_versions.json"
}

locals {
  kosli_cli_layer_arn = jsondecode(data.http.cli_to_layer_mapping.response_body)[var.kosli_cli_version][data.aws_region.current.region]
}

locals {
  kosli_commands = [for env in var.environments : format(
    "kosli snapshot %s %s%s%s",
    env.kosli_environment_type,
    env.kosli_environment_name,
    (
      env.kosli_environment_type == "s3" ? format(" --bucket %s", env.reported_aws_resource_name) :
      env.kosli_environment_type == "ecs" && env.reported_aws_resource_name != null ? format(" --clusters %s", env.reported_aws_resource_name) :
      env.kosli_environment_type == "lambda" && env.reported_aws_resource_name != null ? format(" --function-names %s", env.reported_aws_resource_name) :
      ""
    ),
    env.kosli_command_optional_parameters != null ? " ${env.kosli_command_optional_parameters}" : ""
  )]
}

locals {
  to_be_reported_ecs    = anytrue([for env in var.environments : env.kosli_environment_type == "ecs"])
  to_be_reported_lambda = anytrue([for env in var.environments : env.kosli_environment_type == "lambda"])
  to_be_reported_s3     = anytrue([for env in var.environments : env.kosli_environment_type == "s3"])
}

locals {
  use_secrets_manager = var.kosli_api_token_secret_arn != ""
}

# If the kosli_api_token_ssm_parameter_arn variable is not set, the "kosli_api_token" SSM parameter in the current AWS account is used by default.
locals {
  kosli_api_token_ssm_parameter_arn = var.kosli_api_token_ssm_parameter_arn == "" ? "arn:aws:ssm:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:parameter/kosli_api_token" : var.kosli_api_token_ssm_parameter_arn
}

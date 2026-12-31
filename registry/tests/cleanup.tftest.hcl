mock_provider "aws" {}
variables {
  account_id = "123456789012"
}
run "protect_images" {
  command = plan
  assert {
    condition     = alltrue([for repo in aws_ecr_repository.image : !repo.force_delete])
    error_message = "Default repositories must protect images."
  }
}
run "disposable_images" {
  command = plan
  variables {
    allow_teardown = true
  }
  assert {
    condition     = alltrue([for repo in aws_ecr_repository.image : repo.force_delete])
    error_message = "Disposable repositories must be removable with images."
  }
}

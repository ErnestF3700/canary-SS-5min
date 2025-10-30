variable "aws_region" {
  type    = string
  default = "eu-central-1"
}
variable "canary_name" {
  type    = string
  default = "canary-ss-5m"
}
variable "target_url" {
  type    = string
  default = "https://www.amazon.pl/?&tag=pltxtgoabkde-21&ref=pd_sl_495m6cqh7t_e&adgrpid=152891916173&hvpone=&hvptwo=&hvadid=672254816610&hvpos=&hvnetw=g&hvrand=18380390528655698841&hvqmt=e&hvdev=c&hvdvcmdl=&hvlocint=&hvlocphy=1011346&hvtargid=kwd-12712441&hydadcr=23899_2337620&language=pl_PL"
}
variable "runtime_version" {
  description = "CloudWatch Synthetics runtime"
  type        = string
  default     = "syn-nodejs-puppeteer-12.0"
}

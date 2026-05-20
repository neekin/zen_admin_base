class ErrorsController < ApplicationController
  skip_before_action :authenticate_user!

  STATUS_COPY = {
    400 => [ "请求格式错误", "请求参数无法被服务器理解。" ],
    401 => [ "需要登录", "请登录后继续访问该页面。" ],
    403 => [ "没有权限访问", "当前账号缺少访问该资源所需的权限。" ],
    404 => [ "页面不存在", "目标页面可能已被移动、删除或从未创建。" ],
    422 => [ "请求无法处理", "服务器理解请求，但当前数据无法完成处理。" ],
    500 => [ "服务器异常", "服务端处理请求时发生异常，请稍后再试。" ]
  }.freeze

  def show
    status_code = params.fetch(:code, 500).to_i
    title, subtitle = STATUS_COPY.fetch(status_code, STATUS_COPY[500])

    render inertia: "Errors/Status",
           props: {
             status: status_code,
             title: title,
             subtitle: subtitle
           },
           status: status_code
  end
end

module Jekyll
  class ProjectPages < Generator
    def generate(site)
      site.data.fetch("projects", []).each do |project|
        page = PageWithoutAFile.new(site, site.source, "projects/#{project.fetch('id')}", "index.html")
        page.data.merge!("layout" => "project", "title" => project.fetch("name"),
                         "description" => project["summary"], "project" => project)
        site.pages << page
      end
    end
  end
end

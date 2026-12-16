export default {
  resource: "admin.adminPlugins.show",
  path: "/plugins",
  map() {
    this.route("choujiang-lotteries", { path: "lotteries" });
  },
};
